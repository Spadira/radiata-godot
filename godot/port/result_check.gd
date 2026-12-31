extends SceneTree
## Rules of the result after a fight: what a press does and when it counts, order of the notices, cards of new levels, an ability learned from a companion, exchanging things without room:
##   -s port/result_check.gd -- FOLDER-of-saved-games NUMBER [FOLDER-for-pictures]
## Any saved game of the original does, such as number 0: without two companions the trial takes some along. Before that a fight is really fought: a link is begun, the leader
## strikes the enemies down, and what this 15th fight brings has to be told on the page.

var failed := 0  # how many tests failed
var field: PortField  # the game that runs
var show_: PortResultShow  # what is tested
var data := ""  # folder of the converted data
var shots := ""  # where the pictures go, "" = none


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the report.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("ok    " if right else "WRONG ", what)


## Rounds of the result, without a press; then one press, if wanted.
func _step(rounds: int, press := false, roll := 0.0) -> void:
	for i in rounds:
		show_.step(false, false, roll)
	if press:
		show_.step(true)


## A direction of a controller that goes there and back within one round moves the things by exactly one line, to `to`: the game's own rounds run, as after a fight. moves: [button or axis, how].
func _tap(what: String, to: int, moves: Array) -> void:
	await physics_frame
	for m: Array in moves:
		var e: InputEvent = InputEventJoypadButton.new() if m[1] is bool else InputEventJoypadMotion.new()
		if e is InputEventJoypadButton:
			e.button_index = m[0]
			e.pressed = m[1]
		else:
			e.axis = m[0]
			e.axis_value = m[1]
		e.device = 7
		Input.parse_input_event(e)
	Input.flush_buffered_events()
	var at := []
	for i in 30:
		field._physics_process(1 / 60.0)
		at.append(show_._from)
		await physics_frame
	_say(at.all(func(n: int) -> bool: return n == to), "%s, tapped within one round: one line, once: %s" % [what, at.slice(0, 4)])


## Keeps the picture under this name.
func _shot(name_of: String) -> void:
	if shots:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shots.path_join("result_%s.png" % name_of))


## What the notice that is up is about.
func _up() -> String:
	if not show_._notes or show_.stage != PortResultShow.NOTES:
		return "nothing"
	var n: Dictionary = show_._notes[0]
	return "abilities" if n.has("abilities") else "full" if n.has("full") else n.how


## From the room into the fight of the trial.
func _enter() -> void:
	for i in 30:
		field._physics_process(1 / 60.0)
	field.state.marked = field.state.leads              # a saved game may give the mark to somebody else (Ridley, in number 1), and then only that one begins links
	PortResultTrial.begin(field)
	for i in 400:
		field._physics_process(1 / 60.0)
		if field.fight:
			break
	while is_instance_valid(field.zoom):                 # with a window the old picture zooms away first, and that takes real pictures
		field._physics_process(1 / 60.0)
		await process_frame


## A fight fought to its end by the rules of fights: the leader begins the Line Link and strikes. So that the last blow is his, an enemy can only be brought down while he strikes and no
## companion does. Afterwards the page has to have a notice for each thing this fight completed.
func _fought() -> void:
	PortResultTrial.fill(field, 0, 0, true)
	var fight := field.fight
	var led := fight.led.actor as PortFighter
	var ours := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0)
	var foes := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != 0)
	var linked := false
	var rounds := 0
	while not field.showing and rounds < 60 * 240:
		rounds += 1
		for f in ours:
			f.values.record["hp"] = f.values.most_hp()
		var his := led.striking and not ours.any(func(f: PortFight.Fighter) -> bool: return f.actor != led and (f.actor as PortFighter).striking)
		for f in foes:
			if not (f.actor as PortFighter).defeated:
				f.values.record["hp"] = 1 if his else 9999
		if not linked:
			led.gauge = maxf(led.gauge, PortLinks.NEEDS)
			linked = fight.links.begin(led, PortLinks.LINE, fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor))
		elif rounds % 12 == 0:
			fight.strike = true
		field._physics_process(1 / 60.0)
	show_ = field.showing
	_say(linked and show_ != null, "a fight with a link is fought and won in %d rounds" % rounds)
	if not show_:
		return
	var won := show_.won
	_say(won.learned == [PortResultTrial.TEACHES] and won.attacks.size() == 1 and won.link > 0 and won.people.any(func(o: Dictionary) -> bool: return not o.steps.is_empty()),
			"it brings an ability, an attack, a link and a level: %s, %s, %d" % [won.learned, won.attacks, won.link])
	var told := show_._tell().map(func(n: Dictionary) -> String: return "abilities" if n.has("abilities") else "full" if n.has("full") else n.how)
	_say(told == ["abilities", "link", "ability", "attack"], "and the page tells each: %s" % [told])


## Which page is up in this result.
func _page_of(s: PortResultShow) -> String:
	if s.stage != PortResultShow.NOTES:
		return {PortResultShow.COUNT: "count", PortResultShow.ROOM: "room", PortResultShow.CLOSE: "end"}.get(s.stage, "before")
	var n: Dictionary = s._notes[0]
	return "abilities" if n.has("abilities") else "full" if n.has("full") else n.how


## Another result of the same fight, up to where the experience is counted.
func _another(won: Dictionary) -> PortResultShow:
	var s := PortResultShow.new(field.fight, data, won, field.people.sound, field.mods, false, field.state)
	root.add_child(s)
	for i in PortResultShow.FIRST - 1:
		s.step(false)
	s.step(true)
	for i in PortResultShow.COMES + PortResultShow.PAGE + 20:
		s.step(false)
	return s


## Who presses only while it does not count yet, or holds the button: that press is not kept, and the page comes when the camera has gone its way (script 1 of the scenes beside a fight, words 452 to 458).
func _too_early() -> void:
	var s := PortResultShow.new(field.fight, data, show_.won.duplicate(true), field.people.sound, field.mods, false, field.state)
	root.add_child(s)
	while s.stage == PortResultShow.CHEER and s._rounds < 1000:
		s.step(s._rounds == 109)
	_say(s.stage == PortResultShow.SOFTENS and s._rounds == int(s._path.times[-1]), "pressed once, in round 110: the page is ordered at the end of the camera's way, in round %d" % s._rounds)
	s.free()


## How quick the button is: pressed anew in every round, how many rounds pass from one page to the next. No page may be left out. Counting waits for the cards, a notice stands for
## 30 rounds after it has slid in, that there is no room can be taken away at once.
func _quick() -> void:
	var s := _another(show_.won.duplicate(true))
	var seen := []
	var up := _page_of(s)
	var rounds := 0
	while s.stage < PortResultShow.CLOSE and rounds < 1000:
		s.step(true)
		rounds += 1
		if _page_of(s) != up:
			up = _page_of(s)
			seen.append([up, rounds])
			rounds = 0
		if s.stage == PortResultShow.ROOM:
			break
	var pages := ["abilities", "link", "ability", "attack", "mastered", "full", "room"]
	var quick := seen.map(func(x: Array) -> int: return x[1])
	_say(seen.map(func(x: Array) -> String: return x[0]) == pages and quick[0] in range(60, 130) and quick.slice(1, 6).all(func(n: int) -> bool: return n in range(32, 60)) and quick[6] == 1, "rounds from a press to the next page: %s" % [seen])
	s.free()
	s = _another(show_.won.duplicate(true))
	rounds = 0
	s._given = int(s.won.experience) - 1
	for i in 300:
		s.step(false)
	_say(s.stage == PortResultShow.COUNT and not s._rows.any(func(r: Dictionary) -> bool: return r.card), "without a press nothing comes, also when the cards are over")
	s.step(true)
	_say(_page_of(s) == "abilities", "with one the first notice")
	s.free()
	var bare: Dictionary = show_.won.duplicate(true)
	bare.merge({abilities = [], learned = [], link = 0, attacks = [], mastered = [], left = []}, true)
	s = _another(bare)
	s.step(true)
	for i in 300:
		s.step(false)
	_say(s.stage == PortResultShow.COUNT, "with nothing to tell the page stands until a press")
	s.step(true)
	_say(s.stage == PortResultShow.CLOSE, "and goes with it")
	s.free()


## Which buttons go on while the page is up: cross, and on the keyboard Enter; circle, triangle and L1 do nothing (ResultPage_StepCount).
func _buttons() -> void:
	var on := []
	for what: Variant in [KEY_E, KEY_T, KEY_C, KEY_SPACE, KEY_ENTER, JOY_BUTTON_B, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_A]:
		var e: InputEvent = InputEventKey.new() if on.size() < 5 else InputEventJoypadButton.new()
		if e is InputEventKey:
			e.physical_keycode = what
		else:
			e.button_index = what
			e.device = 7
		e.pressed = true
		field._talk = false
		field._unhandled_input(e)
		on.append(field._talk)
	field._talk = false
	field._kick = false
	_say(field.showing != null and not field.page, "a page is up, none lies over it")
	_say(on == [false, false, false, true, true, false, false, false, true], "keys E, T, C, Space, Enter, then circle, triangle, L1, cross of a controller go on: %s" % [on])


## The picture of an ailment beside a person: not at the healthy, not at the defeated, and gone when a new level has healed him (ResultRow_Draw). At level 99 nothing is missing.
func _ailments() -> void:
	var won: Dictionary = show_.won.duplicate(true)
	var one: Dictionary = won.people[0]
	var other: Dictionary = won.people[-1]
	one.before["ailment"] = PortEffects.POISONED
	one.steps = []
	other.before["ailment"] = PortEffects.POISONED
	other.stands = false
	other.before["level"] = PortRecords.MOST_LEVEL
	other.steps = []
	var s := _another(won)
	if not s._drawn:
		_say(false, "the page is not drawn")
		return
	for i in 60:
		s.step(false)
	_say(s._drawn._ills.keys() == [0] and not s._drawn._ills[0].part(2).bits & PortFlat.HIDDEN, "ill, healthy and defeated: pictures at rows %s" % [s._drawn._ills.keys()])
	_say(s._rows[-1].next == 0 and s._drawn._rows[-1].part(7).number.count(0) == 1, "level 99: %d is missing, and it stands there" % s._rows[-1].next)
	await _shot("ailment")
	s._rows[0].healed = true
	s.step(false)
	_say(s._drawn._ills.is_empty(), "healed by a new level: it goes")
	s.free()


## Starts the fight, wins it, and goes through all of it by hand.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	shots = args[2] if args.size() > 2 else ""
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortSave.folder = "user://result_check"
	PortSave.cards = args[0]
	field = PortSave.go_on(root, PortSaveOriginal.read(PortSaveOriginal.files(args[0])[int(args[1])], data), data, Mods.new(data.path_join("../mods"), false))
	field.set_physics_process(false)
	var kept := field
	await _enter()
	_say(field.people.led.clothes > 1 and field.fight.led.model == field.people.led.clothes, "Jack fights in the figure of his armour: %d" % field.fight.led.model)
	_fought()
	kept.free()
	field = PortSave.go_on(root, PortSaveOriginal.read(PortSaveOriginal.files(args[0])[int(args[1])], data), data, Mods.new(data.path_join("../mods"), false))
	field.set_physics_process(false)
	await _enter()
	PortResultTrial.fill(field)
	var learner := field.state.leads
	field.press_talk()
	for i in 10:
		field._physics_process(1 / 60.0)
		if field.showing:
			break
	show_ = field.showing
	_say(show_ != null, "the fight is won")
	_say(show_.won.things.filter(func(x: Array) -> bool: return x[0] == 578).size() == 1 and show_.won.left.size() == PortResultTrial.THINGS.size() - PortResultTrial.FITS, "the same thing stands there once; without room: %s" % [show_.won.left])
	_say(show_.won.learned == [PortResultTrial.TEACHES] and field.state.flag(PortRewards.ABILITIES + (PortResultTrial.TEACHES - 1) * 3, 2) == 1, "with the 15th fight in a link the leader knows the companion's ability")
	_buttons()
	_too_early()
	_quick()
	await _ailments()
	for i in PortResultShow.FIRST - 1:
		show_.step(true, false, float(i % 2))            # presses and "down" while they cheer
	_say(show_.stage == PortResultShow.CHEER and show_._from == 0 and show_.lens.on == false, "a press in the first 119 rounds does nothing, nor does down: %d" % show_._rounds)
	show_.step(true)
	_say(show_.stage == PortResultShow.SOFTENS and show_.lens.on and show_._drawn.up() and show_._drawn._sums == null, "the 120th one orders the page: what is behind it gets soft, nothing of the page is there")
	_step(PortResultShow.COMES - 1, false, 1.0)
	_say(show_.stage == PortResultShow.SOFTENS and show_._drawn._sums == null and show_._from == 0, "29 rounds later neither")
	_step(1)
	_say(show_.stage == PortResultShow.OPEN and show_._drawn._sums != null, "in the 30th it comes")
	show_.step(false, false, 1.0)
	_step(1)
	_say(show_._from == 0, "down while the box of the things slides in is lost")
	_step(PortResultShow.PAGE + 8)
	_say(show_.stage == PortResultShow.COUNT and show_._given > 0 and show_._given < 60, "it counts, one for each round: %d" % show_._given)
	_step(0, true)
	var cards := show_._rows.filter(func(r: Dictionary) -> bool: return r.card)
	_say(show_._given == int(show_.won.experience) and cards.size() >= 2 and not cards[0].new, "a press counts all of it, the cards of two show what was before")
	_say(_up() == "nothing", "no notice beside the cards")
	_step(6)
	_say(cards.all(func(r: Dictionary) -> bool: return r.card and not r.new), "until the cards have slid in they show the old values")
	_step(8)
	_say(cards.all(func(r: Dictionary) -> bool: return r.new and r.shows.level == r.was.level + 1 and r.hp == r.most), "then the new ones, and he is healed")
	await _shot("cards")
	_step(50)
	_say(cards.all(func(r: Dictionary) -> bool: return not r.card) and _up() == "nothing", "a second after the press they go by themselves")
	_say(show_.won.people.all(func(o: Dictionary) -> bool: return o.marked == (o.who == field.state.marked)), "the sign of the leader is at who has the mark")
	_step(0, true)
	var from := show_._from
	_step(1, false, 1.0)
	_say(show_._from == from + 1 and show_._drawn.rolling(), "down moves the things by one line")
	_step(2, false, 1.0)
	_step(20)
	_say(show_._from == from + 1 and not show_._drawn.rolling(), "held it does not go on")
	await _tap("the button up", from, [[JOY_BUTTON_DPAD_UP, true], [JOY_BUTTON_DPAD_UP, false]])
	await _tap("the stick down", from + 1, [[JOY_AXIS_LEFT_Y, 0.9], [JOY_AXIS_LEFT_Y, 0.0]])
	for what: String in ["abilities", "link", "ability", "attack", "mastered", "full"]:
		_say(_up() == what, "notice: %s (%s)" % [what, _up()])
		_step(45)
		await _shot(what)                                # while the light over a new mark or a mastered weapon shines
		_step(35)
		_step(0, true)
	_say(show_.stage == PortResultShow.ROOM and show_.wants_room, "then the page for exchanging")
	_step(1)
	field._show_page(PortExchangePage.open(field, show_.won.left, show_._drawn), func(_a: Variant) -> void: show_.has_room())
	await _exchange(learner)
	_say(show_.stage == PortResultShow.CLOSE, "after it the end")
	_step(PortResultShow.CLOSES)
	_say(show_._drawn.flat.things.size() <= 2, "nothing stays behind: %d" % show_._drawn.flat.things.size())
	print("%d WRONG" % failed)
	OS.kill(OS.get_process_id())


## Lets the page draw for so many pictures.
func _pictures(n: int) -> void:
	for i in n:
		await process_frame


## Both lists, their ends, an exchange there and back, "End?".
func _exchange(who: int) -> void:
	var p := field.page as PortExchangePage
	var bag: Dictionary = field.state.things[who]
	await _pictures(40)
	_say(p.list == p.things and p.things.at == 0 and p.things.end() == p.won.size(), "the hand begins at the first won thing")
	p.act("up")
	_say(p.things.at == p.things.end() and p.things.first == 0, "up from there: End, the lines stay")
	p.act("up")
	await _pictures(40)
	_say(p.things.at == p.things.end() - 1 and p.things.first == p.things.end() - p.things.shown, "up from End: the last thing")
	p.act("down")
	p.act("down")
	await _pictures(40)
	_say(p.things.at == 0 and p.things.first == 0, "down, down: End, then the first again")
	p.things.at = p.won.find_custom(func(x: Array) -> bool: return PortBag.single(field.data, x[0]) and int(PortBag.thing(field.data, x[0]).get("bits", 0)) & 0x80 != 0)
	var new: Array = p.won[p.things.at].duplicate()
	p.act("yes")
	_say(p.list == p.bag, "a won thing chosen: the bag has the hand")
	p.act("no")
	_say(p.list == p.things and p.picture != null, "back: the won things have it")
	p.act("yes")
	p.bag.at = range(p.own.size()).filter(func(i: int) -> bool: return p.bag.texts[i][2] and not PortBag.single(field.data, p.own[i][0]))[0]
	p.bag.draw_up()
	var old: Array = p.own[p.bag.at].duplicate()
	await _pictures(40)
	await _shot("bag")
	p.act("yes")
	_say(bag.has(new[0]) and not bag.has(old[0]) and p.won[p.things.at][0] == old[0] and p.won[p.things.at][1] == old[1] and p.list == p.things, "own %s and won %s have changed places" % [old, new])
	_say(p.things.texts[p.things.at][2], "his own thing can be chosen again, though it is a pile")
	p.act("yes")
	p.bag.at = range(p.own.size()).filter(func(i: int) -> bool: return p.own[i][0] == new[0] and p.bag.texts[i][2])[0]
	p.act("yes")
	_say(bag.get(old[0], 0) == old[1], "and back")
	var worn := range(p.own.size()).filter(func(i: int) -> bool: return p.own[i][2])
	p.act("yes")
	if worn:
		p.bag.at = worn[0]
		p.act("yes")
		_say(p.list == p.bag, "what is worn cannot be chosen")
	p.act("no")
	p.act("no")
	_say(p.things.at == p.things.end() and not p.above, "back goes to End")
	p.act("no")
	_say(p.above is PortQuestion, "and asks there")
	p.above.act("up")
	_say(p.above.list.at == 0, "its answers do not go round")
	p.above.act("no")
	_say(field.page == p and not p.above, "no: one goes on")
	p.act("yes")
	p.above.act("yes")
	await _pictures(2)
	_say(field.page == null, "yes ends it")
