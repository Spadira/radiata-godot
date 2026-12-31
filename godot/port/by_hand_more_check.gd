extends SceneTree
## What by_hand_check.gd leaves out of title and fights, with real presses too: going on with a saved game, loading one, one that is damaged, the title by mouse;
## the volty attack of Jack with each kind of weapon and of companions the player leads; things on companions, on enemies, for all, and the one that brings somebody back.
##   --headless --fixed-fps 60 -s port/by_hand_more_check.gd -- [CASE ..] [say]      CASE: title, volty, things
##   PICTURES=FOLDER with a window: a picture every 30 rounds of each volty film and each thing is saved there

const CASES := ["title", "volty", "things"]
const WHERE := 0x142               # room of the fight
const FOE := 1020                  # creature
const WEAPONS := {1: 81, 2: 101, 3: 122, 4: 142}      # kind -> one of it, for Jack
const COMPANIONS := [2, 3, 10, 53]     # one after the other in his party: sword, mage and others with a film of their own
const HURT := 868                  # brings somebody back
const THINGS := [[823, 2, "a herb on a companion"], [852, 1, "pills on himself"], [829, 0, "a stone chip for all"], [856, -1, "powder thrown at an enemy"], [867, -1, "the Analysis Ball on an enemy"], [HURT, 2, "nectar on a defeated companion"],
		[866, 0, "the Flee Ball"]]      # thing, on whom: a person, 0 = nobody is asked for, -1 = the first enemy
const MARKED := 211                 # that variable
const EVERY := 30                  # rounds between two pictures

var wrong := 0                     # tests that failed
var data := ""
var says := false
var folder := OS.get_environment("PICTURES")
var _shot := 0                     # rounds since the last picture


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## All cases that are asked for.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	if DisplayServer.get_name() == "headless":           # else the window has 64 x 64 points, and the mouse hits nothing
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		root.content_scale_size = Vector2i(1280, 720)
	PortSettings.kept_in = "user://by_hand_more_settings.json"
	PortSave.folder = "user://by_hand_more"              # its own saved games
	PortSave.cards = "user://no_card"
	await process_frame
	var args := OS.get_cmdline_user_args()
	says = "say" in args
	var cases := CASES.filter(func(c: String) -> bool: return c in args)
	for c: String in cases if cases else CASES:
		await call("_" + c)
	print("by_hand_more_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A player with these hands.
func _player(sort: int) -> PortByHand:
	var p := PortByHand.of(self, sort)
	p.says = says
	return p


## He is done: what went wrong with him counts, and his game goes.
func _done(p: PortByHand) -> void:
	p.hands.rest()
	wrong += p.troubles.size() + p.ends.size()
	for n in root.get_children():
		if n is PortField or n is PortTitle:
			n.queue_free()
	await process_frame
	await process_frame


## A picture now and then, while something is to be seen.
func _look(what: String) -> void:
	_shot += 1
	if folder and _shot % EVERY == 1 and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder.path_join("%s_%04d.png" % [what, _shot]))


# ---- the title

## Two saved games are laid out; then with each of the four devices: "Continue", "Load" with the older one, and with the newest one damaged.
func _title() -> void:
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	for file in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(file))
	var f := _new("a3")
	await process_frame
	for n: int in [1, 2]:                                # the second is newer and has another number in a variable no script uses
		f.state.vars[MARKED] = n * 111
		var d := PortSave.take(f)
		d.date = "2026-01-0%d 10:00:00" % n
		PortSave.write(n, d)
	f.queue_free()
	var whole := FileAccess.get_file_as_string(PortSave.path_of(2))
	for sort in 4:
		var name_of: String = PortHands.NAMES[sort] if sort < 3 else "mouse"
		for how: String in ["Continue", "Load", "damaged"]:
			FileAccess.open(PortSave.path_of(2), FileAccess.WRITE).store_string("{ damaged" if how == "damaged" else whole)
			var p := _player(mini(sort, 2))
			var t := PortTitle.open(root, data, Mods.new("", true))
			await p.round_(60)
			for i in 10:
				if p.page() == t:
					break
				await p.tap("cross")
			for i in 60:                                     # in a window the opening comes first; a press shortens it
				if not t.stage or t.stage.there():
					break
				await p.tap("start")
				await p.round_(20)
			await p.round_(30)
			await _look("title_%s_%s" % [name_of.replace(" ", "_"), how])
			_shot = 0
			if how == "damaged":                             # it is in the list, but cannot be loaded; "Continue" takes the one before
				await _line(p, t, 2, sort == 3)
				var l := p.page() as PortSavePage
				_say(l != null, "%s: Load opens" % name_of)
				if l:
					await _line(p, l, l._lines.find(2), sort == 3)
					await p.round_(30)
					_say(not p.field() and p.page() != t, "%s: a damaged game is refused with a word" % name_of)
					for i in 6:                              # out again, whatever he was told
						if p.page() == t:
							break
						await p.leaves(p.page())
						await p.round_(20)
					_say(p.page() == t, "%s: and back to the title" % name_of)
				if p.page() == t:
					await _line(p, t, 0, sort == 3)
			elif how == "Load":
				await _line(p, t, 2, sort == 3)
				var l := p.page() as PortSavePage
				if l:
					await _line(p, l, l._lines.find(1), sort == 3)
			else:
				await _line(p, t, 0, sort == 3)
			for i in 600:
				if p.field() and not p.page():
					break
				if p.page() is PortQuestion:
					await _line(p, p.page(), 0, sort == 3)
				elif p.page() is PortSavePage and (p.page() as PortSavePage).told:      # "Loading complete."
					await p.tap("cross")
				await p.round_()
			var got := p.field().state.vars[MARKED] if p.field() else -1
			_say(got == (222 if how == "Continue" else 111) and not is_instance_valid(t), "%s, %s: the right game goes on: %d" % [name_of, how, got])
			await _done(p)


## Chooses a line of a page: with the buttons of these hands, or with a click on it.
func _line(p: PortByHand, page: PortPage, n: int, by_mouse: bool) -> void:
	if not by_mouse:
		await p.picks(page, n)
		await p.round_(10)
		return
	await p.round_(30)                                   # it has to stand before it can be hit
	var big := root.get_visible_rect().size
	for y in range(4, int(big.y), 6):
		for x in range(4, int(big.x), 20):
			var at := Vector2(x, y)
			if page._under(at) != n:
				continue
			for k in 3:                                      # there, down, up
				var e: InputEventMouse = InputEventMouseMotion.new() if k == 0 else InputEventMouseButton.new()
				e.position = root.get_final_transform() * at
				e.global_position = e.position
				if e is InputEventMouseMotion:
					e.relative = Vector2(9, 0)
				else:
					e.button_index = MOUSE_BUTTON_LEFT
					e.pressed = k == 1
				Input.parse_input_event(e)
				Input.flush_buffered_events()
				await p.round_(3)
			await p.round_(10)
			return
	p.trouble("line %d of %s is nowhere under the mouse" % [n, page.get_script().get_global_name()])


# ---- the fight

## A game in this room.
func _new(room: String) -> PortField:
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	f.set_meta("pages", true)
	f.start(data, Mods.new("", true), room, 1)
	return f


## A fight against two creatures that stay up, with these people beside Jack and this weapon in his hand. null = it does not begin.
func _fight(p: PortByHand, party: Array, weapon: int) -> PortField:
	var f := _new("a3")
	f.hand_out()
	var s := f.state
	for who: int in party:
		s.party.append([who, 0])
	for n in range(1, 5):
		s.flags[PortVolty.LEARNED + n] = 1
	s.flags[PortFightMenu.COMMANDS] = 1
	for t: Array in THINGS:
		s.things.get_or_add(1, {})[t[0]] = 3
	for n: int in s.worn[1].keys():
		if int(PortBag.thing(data, n).get("kind", 0)) == 1:
			s.worn[1].erase(n)
	PortBag.add(s, data, 1, weapon, 1)
	s.worn[1][weapon] = 1
	f.people.days.back = f.people.room
	f.people.days.fight = {room = WHERE, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for i in 2:
		f.people.days.against(FOE, i, PackedInt64Array([160 + i, 20, 1]))
	f.people.days.fighting = true
	while p.rounds < 1200 and not (f.fight and f.fight.led and (f.fight.led.actor as PortFighter).state() in [1, 2] and not is_instance_valid(f.zoom)):
		await p.round_()
	if not f.fight:
		return null
	_last(f)
	return f


## Everybody who stands lasts.
func _last(f: PortField) -> void:
	for o in f.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return not o.actor.defeated):
		o.values.record["hp"] = 9000
		o.values.bonus["hp"] = 9000


## The volty attack of Jack with four kinds of weapon, then of each companion after R2 has given him to the player.
func _volty() -> void:
	var n := 0
	var only := OS.get_environment("ONLY")               # one of Jack's weapons alone, by its kind
	for kind: int in [int(only)] if only else WEAPONS.keys():
		var p := _player((kind - 1) % 3)
		n += 1
		var f := await _fight(p, [2], WEAPONS[kind])
		_say(f != null, "Jack with a weapon of kind %d: the fight begins" % kind)
		if f:
			await _strikes(p, f, f.fight.led.actor, "Jack, weapon of kind %d, %s" % [kind, PortHands.NAMES[p.hands.sort]], "volty_1_%d" % kind)
		await _done(p)
	for who: int in [] if only else COMPANIONS:
		var p := _player(n % 3)
		n += 1
		var f := await _fight(p, [who], WEAPONS[1])
		_say(f != null, "person %d: the fight begins" % who)
		if f:
			for i in 20:
				if f.fight.led.id == who:
					break
				await p.tap("R2")
				await p.round_(20)
			_say(f.fight.led.id == who, "person %d: R2 gives him to the player" % who)
			if f.fight.led.id == who:
				await _strikes(p, f, f.fight.led.actor, "person %d, %s" % [who, PortHands.NAMES[p.hands.sort]], "volty_%d" % who)
		await _done(p)


## Square and cross together until the film begins; it is watched to its end while buttons are pressed; the enemy has lost HP, the gauge is empty, he can walk.
func _strikes(p: PortByHand, f: PortField, me: PortFighter, name_of: String, picture: String) -> void:
	if not PortBlast.has(me):
		_say(false, "%s: has no volty attack" % name_of)
		return
	for i in 80:
		if not f.fight or f.fight.blast:
			break
		me.volty.put(PortVolty.FULL)
		_last(f)
		p.hands.button("square", true)
		p.hands.button("cross", true)
		for k in 20:
			await p.round_()
			if f.fight and f.fight.blast:
				break
		p.hands.button("square", false)
		p.hands.button("cross", false)
		if not (f.fight and f.fight.blast):
			await p.round_(20)
	_say(f.fight and f.fight.blast and f.fight.blast.by == me, "%s: square and cross begin the volty attack" % name_of)
	if not f.fight or not f.fight.blast:
		print("    state %d, gauge %d, target %s, forbidden %d, asks %s, could %s, breaks off %s, may attack %s" % [me.state(), me.volty.now(), me.target != null, me.forbidden, me.asks_blast, me.could_blast, me.can_break_off(), me.effects.lets(PortEffects.LETS_ATTACK)])
		return
	var on: PortFighter = f.fight.blast.on
	var had := int(on.values.record["hp"])
	var since := p.rounds
	var filmed := f.fight.blast.film != null
	_shot = 0
	while f.fight and f.fight.blast and p.rounds < since + 6000:
		await p.round_()
		await _look(picture)
		if _shot % 11 == 0:
			await p.anything()
			if f.page:                                       # start may stop the film (Pause_IsAllowed asks for videos only), nothing else opens
				_say(f.page is PortPause, "%s: start stops the film" % name_of)
				await p.leaves(f.page)
	_say(filmed and not (f.fight and f.fight.blast), "%s: a film of %d rounds" % [name_of, p.rounds - since])
	_say(int(on.values.record["hp"]) < had, "%s: the enemy lost %d HP" % [name_of, had - int(on.values.record["hp"])])
	_say(me.volty.now() < PortVolty.FULL, "%s: the gauge is used up: %d" % [name_of, me.volty.now()])
	await p.round_(60)
	var was := me.at
	for i in 40:                                         # a blow may keep him for a while
		if me.at.distance_to(was) > 20:
			break
		p.hands.walk(Vector2(0, 1), true)
		await p.round_(30)
	p.hands.walk(Vector2.ZERO, true)
	_say(me.at.distance_to(was) > 20, "%s: behind it he walks again" % name_of)


## Each thing from the menu of the fight, one after the other in one fight; the Flee Ball last.
func _things() -> void:
	var p := _player(PortHands.STICK)
	var f := await _fight(p, [2, 3], WEAPONS[1])
	_say(f != null, "things: the fight begins")
	if not f:
		return
	var me := f.fight.led.actor as PortFighter
	for t: Array in THINGS:
		if not f.fight:
			break
		var friend: PortFighter = f.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0].actor
		if t[0] == HURT:
			friend.values.record["hp"] = 0
			friend.die()
			for i in 1500:                                   # it is only for somebody who has faded away
				if not friend.shown:
					break
				await p.round_()
				_last(f)
			_say(friend.defeated and not friend.shown, "%s: he has fallen and is gone" % t[2])
		else:
			_last(f)
			for o in f.fight.fighters:
				if o.side == me.side:
					o.values.record["hp"] = 50
		for i in 40:                                         # L1 is refused while he is struck
			await p.tap("L1")
			if f.page:
				break
			await p.round_(10)
		var m := f.page as PortFightMenu
		if not m:
			_say(false, "%s: the menu does not open" % t[2])
			break
		while is_instance_valid(m) and m.step != PortFightMenu.WHICH_THING:
			await p.tap("L1")
		var had: int = f.state.things[1].get(t[0], 0)
		await p.picks(m, m._of_line.find(t[0]))
		var asks := is_instance_valid(m) and m.step == PortFightMenu.USE_ON
		_say(asks == (t[1] != 0), "%s: %s" % [t[2], "asks on whom" if asks else "asks nobody"])
		if asks:
			var who := 0
			for i in m._of_line.size():
				var o := m._of_line[i] as PortFighter
				if o and (t[1] == -1 and o.side != me.side or o == me and t[1] == 1 or o == friend and t[1] == 2):
					who = i
					break
			await p.picks(m, who)
		var began := false                                   # its show was there
		var ended := false
		_shot = 0
		for i in 900:
			if not f.fight:
				break
			began = began or f.fight.thing != null or f.state.things[1].get(t[0], 0) < had     # the Flee Ball is thrown before one can look
			if began and not f.fight.thing and i > 200 and (t[0] != PortThingShow.ANALYSIS or f.fight.card):      # its card waits until the ball has got there
				ended = true
				break
			await p.round_()
			await _look("thing_%d" % t[0])
		if t[0] == PortThingShow.ANALYSIS:                   # its card stays until a button is pressed, but not in the first second
			_say(f.fight.card != null, "%s: its card is there" % t[2])
			await p.round_(PortEnemyCard.DEAF)
			await p.tap("circle")
			await p.round_(30)
			_say(f.fight.card == null, "%s: and goes with circle" % t[2])
		_say(began and (ended or not f.fight), "%s: used, and its show ends" % t[2])
		_say(f.state.things[1].get(t[0], 0) == had - 1, "%s: one less in the bag" % t[2])
		if not f.fight:
			break
		match int(t[0]):
			823: _say(int(friend.values.record["hp"]) > 50, "%s: HP %d" % [t[2], friend.values.record["hp"]])
			829: _say(f.fight.fighters.all(func(o: PortFight.Fighter) -> bool: return o.side != me.side or int(o.values.record["hp"]) > 50), "%s: all of his side have more" % t[2])
			HURT: _say(not friend.defeated and int(friend.values.record["hp"]) > 0, "%s: he stands again with HP %d" % [t[2], friend.values.record["hp"]])
			866: print("       %s: they did not get away; one in ten does not" % t[2])
	while p.rounds < 30000 and not p.ends and (f.fight or f.showing):
		await p.goes_on()
	_say(not f.fight, "things: the fight is over")
	await _done(p)
