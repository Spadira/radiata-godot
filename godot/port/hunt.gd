extends SceneTree
## A player who presses buttons by chance, to find what nobody has thought of. Faster than real time, and every run can be repeated by its seed:
##   --headless --fixed-fps 60 -s port/hunt.gd -- SEEDS ROUNDS [for=SECONDS] [say] [trace] [odd]
## SEEDS "7" or "1-6"; ROUNDS 60ths of a second of the game for each seed; for= ends the whole run after so many real seconds; "odd" saves and loads at odd moments most of the time; "say" writes down every single action, "trace" where everybody is every ten rounds, to see where two runs of one seed part.
## The short mode for the usual checks is "1-4 2500", the long one "11-30 60000". The last line counts what was found: "0 WRONG" is right.
## It starts from a new game, saved games of the original and states of the story robot (data/hunt, made by tools/hunt_starts.py), or without those from new games only.
## What it does is in this file, what it watches in hunt_watch.gd. It keeps its games in a folder of its own.

const PAD := 7                     # number of the made-up controller
const FOLDER := "user://hunt"      # its own saved games
const PLACES := 4                  # of them it uses so many
const PAGE_PRESSES := 25           # so often it presses at most before it wants to leave a page
const LEAVES_BY := 90              # presses of circle after which a page has to be closed
const FIGHT_ROOMS := ["142", "143", "144", "145", "146", "149", "16d", "170", "1ea", "1f0", "2b5", "2ba", "2dc", "2f5", "3a", "5a", "8e", "fb", "100", "12a"]      # for the fights it starts itself: they have places for both sides
const GOES := {wander = 7, person = 9, door = 9, elsewhere = 5, menu = 4, map = 1, pause = 1, mash = 2, fight = 3, save = 2, load = 2, night = 1, late = 1, shop = 1, party = 2, twin = 3, odd = 4, statue = 1, turbo = 1, gift = 1}      # how often it does what, as shares

const TWINS := 240                 # rounds both of a pair go on
const MEMORY := 10000              # rounds between two lines about the memory
var dice := RandomNumberGenerator.new()      # its own, so that what the game rolls does not change what it does
var watch: PortHuntWatch
var data := ""
var mods: Mods
var known := {fight = [1012, 1039, 1022], party = [2, 3, 5]}      # whom the scripts send into fights and let join (tools/hunt_starts.py who); others have records nobody made
var originals: PackedStringArray = []        # saved games of the original
var robots: PackedStringArray = []           # states of the story robot
var _friends: Array = []           # all who can be friends and have a record
var says := false
var _goes := GOES.duplicate()       # the shares of this run
var traces := false
var number := 0                    # the seed
var _leaves_since := 0             # the picture since which he only wants out of the page
var rounds := 0                    # of this seed
var last := 0                      # and how many it gets
var rate := 1                      # rounds for each picture: 1 is a computer with 60 pictures a second, 4 one with 15
var _rooms: PackedStringArray = []           # all there are
var _until := 1 << 60              # msec: the run is to be over then
var _free_was: Array = []          # where he was free last: [room, fight, scene, game]
var _odd := {}                     # while he saves and loads at an odd moment: see _go_odd; {} = he does not
var _held := {}                    # button -> true while it is down
var _mood := "auto"                # how this fight is fought
var _mood_for := 0                 # number of the fight the mood was chosen for
var _pages_open := 0               # presses since this page came up
var _page_was := 0                 # its number


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## Reads what is asked for (seeds FROM-TO, rounds for each, for=SECONDS, say, trace, odd, holds), finds the states to begin with, plays each seed and reports.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortPad.made_up = [PAD]
	PortSettings.kept_in = FOLDER + "_settings.json"     # he changes them too, and other checks read the usual file
	DirAccess.remove_absolute(PortSettings.kept_in)      # of a run that was stopped
	PortSave.folder = FOLDER
	originals = PortSaveOriginal.files(data.path_join("hunt/card"))
	PortSave.cards = data.path_join("hunt/card")
	for name in DirAccess.get_files_at(data.path_join("hunt")):
		var path := data.path_join("hunt").path_join(name)
		if (JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary).get("playing", []).is_empty():      # in the middle of a scene nobody can save; what the scene has loaded before would be missing
			robots.append(path)
	if FileAccess.file_exists(data.path_join("hunt/who/who.json")):
		known = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("hunt/who/who.json")))
	if not originals and not robots:
		print("only new games: data/hunt is empty (tools/hunt_starts.py)")
	for a in args:
		says = says or a == "say"
		traces = traces or a == "trace"
		if a == "odd":
			_goes.odd = 60
		if a.begins_with("for="):
			_until = Time.get_ticks_msec() + int(a.trim_prefix("for=")) * 1000
	last = int(args[1]) if args.size() > 1 else 2500
	watch = PortHuntWatch.new(self)
	if not watch:                                        # it does not fit the game any more: say so instead of going round for nothing
		print("1 WRONG: hunt_watch.gd cannot be read")
		OS.kill(OS.get_process_id())
	var seeds := (args[0] if args else "1-4").split("-")
	for n in range(int(seeds[0]), int(seeds[-1]) + 1):
		if Time.get_ticks_msec() < _until:
			await _play(n)
	Engine.time_scale = 1
	if "holds" in args:
		watch.holds()
	watch.report()
	OS.kill(OS.get_process_id())


# ---- one seed

## One seed: a game is begun or loaded and pressed at random until its rounds are over; what is on the screen decides who presses.
func _play(n: int) -> void:
	number = n
	rounds = 0
	dice.seed = n
	seed(n)
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	watch.begin(n)
	_mood_for = 0
	rate = [1, 2, 4][n % 3]
	_set_rate()
	_begin()
	while rounds < last and Time.get_ticks_msec() < _until:
		var f := field()
		if not f:
			await _at_title()
		elif f.page:
			await _at_page(f)
		elif f.fight:
			await _at_fight(f)
		elif f.people.message.up:
			await _listen(f)
		elif not f.may_open_menu():
			await _wait(f)
		else:
			await _free(f)
	for b: String in _held.keys():
		_button(b, false)
	stick(Vector2.ZERO)
	PortTurbo.turn(false)
	DirAccess.remove_absolute(PortSettings.kept_in)      # every seed begins with the usual settings
	PortSettings.now = PortSettings.USUAL.duplicate()
	PortSettings._known = true
	for c in root.get_children():
		if c is PortField or c is PortTitle:
			c.queue_free()
	await round_()
	await round_()
	watch.end()


## The turbo of the game sets the same two numbers, and back to 60.
func _set_rate() -> void:
	Engine.physics_ticks_per_second = 60 * rate
	Engine.max_physics_steps_per_frame = 8
	Engine.time_scale = rate                             # what goes by the time between two pictures has to keep up


## Where the seed begins: a new game, a saved game of the original, or a state of the story robot.
func _begin() -> void:
	var way: String = ["new", "original", "robot", "robot", "original", "robot", "robot", "original", "robot", "robot"][(number - 1) % 10]
	var d := {}
	if way == "original" and originals:
		d = PortSaveOriginal.read(originals[number / 3 % originals.size()], data)
	elif way == "robot" and robots:
		d = PortHuntWatch.of_robot(robots[dice.randi() % robots.size()], data)
	act("begins: %s, room %s" % [way, d.get("room", "-")])
	var title := PortTitle.open(root, data, mods)
	if way == "new" or not d:
		title._new_game()
	else:
		title._go_on(JSON.parse_string(JSON.stringify(d)))
	var f := field()
	if f:
		f.set_meta("pages", true)                            # headless the scripts' pages would count as left at once


## The game that runs, null = none.
func field() -> PortField:
	for c in root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			return c
	return null


## The title, if it is there; else null.
func title_page() -> PortTitle:
	for c in root.get_children():
		if c is PortTitle and not c.is_queued_for_deletion():
			return c
	return null


## One round of the game, and a look at everything.
func round_(n := 1) -> void:
	for i in n:
		await physics_frame
		rounds += 1
		var f := field()
		if f and not f.has_meta("pages"):
			f.set_meta("pages", true)
		_wait_for_readers()
		PortHuntWatch.bound("seed %d, round %d" % [number, rounds])
		if f and f.fight:
			_fix_brains(f.fight)
		watch.look(f)
		if rounds % MEMORY == 0:
			watch.memory()
		if _odd:
			_odd_round()
		if traces and f and rounds % 10 == 0:
			print("%d.%d trace %s" % [number, rounds, PortHuntWatch.trace(f)])


## Rooms and figures come from other threads whenever the disk is ready; here always before the next round, so that a run can be repeated.
func _wait_for_readers() -> void:
	for tasks: Dictionary in [PortStock._tasks, PortMoves._tasks, PortKnown._tasks]:
		for t: Array in tasks.values():
			while not WorkerThreadPool.is_task_completed(t[0]):      # not PortStock.wait: whoever asks for it takes it from the list himself
				RenderingServer.force_sync()                     # figures with fur ask the drawing for their corners
				OS.delay_usec(200)


## The computer's fighters each throw dice of their own, which begin anywhere; here they follow from the seed.
func _fix_brains(fight: PortFight) -> void:
	for o in fight.fighters:
		var brain: PortBrain = (o.actor as PortFighter).brain
		if brain and not brain.has_meta("fixed"):
			brain.set_meta("fixed", true)
			brain.dice.seed = dice.randi()


## Notes what is done, for the way to repeat it.
func act(what: String) -> void:
	watch.did(what)
	if says:
		print("%d.%d  %s" % [number, rounds, what])


## true in percent of 100 cases, by the seed's own dice.
func chance(percent: int) -> bool:
	return dice.randi() % 100 < percent


## One of these by chance.
func one_of(what: Array) -> Variant:
	return what[dice.randi() % what.size()]


# ---- the made-up controller

## Presses or lets go a button of the made-up controller. b: its name on the original's controller; L2 and R2 are axes.
func _button(b: String, on: bool) -> void:
	if PortPad.TRIGGERS.has(b):
		_axis(PortPad.TRIGGERS[b], float(on))
	else:
		var e := InputEventJoypadButton.new()
		e.button_index = PortPad.BUTTONS[b][0]
		e.pressed = on
		e.device = PAD
		Input.parse_input_event(e)
	Input.flush_buffered_events()                        # else it would wait for the next picture
	if on:
		_held[b] = true
	else:
		_held.erase(b)


## Puts an axis of the made-up controller to x: -1 to 1, a trigger 0 to 1.
func _axis(a: JoyAxis, x: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = x
	e.device = PAD
	Input.parse_input_event(e)


## x to the right, y down, up to 1.
func stick(s: Vector2) -> void:
	_axis(JOY_AXIS_LEFT_X, s.x)
	_axis(JOY_AXIS_LEFT_Y, s.y)
	Input.flush_buffered_events()                        # as for the buttons; else a run could not be repeated


## A button is held for_ rounds and let go for one.
func tap(b: String, for_ := 2) -> void:
	_button(b, true)
	await round_(for_)
	_button(b, false)
	await round_()


## Several at once, let go one after the other.
func _mash() -> void:
	var some := []
	for i in dice.randi_range(2, 4):
		some.append(one_of(PortPad.BUTTONS.keys()))
	act("presses at once " + ", ".join(some))
	for b: String in some:
		_button(b, true)
	await round_(dice.randi_range(1, 4))
	for b: String in some:
		_button(b, false)
		await round_(dice.randi() % 2)
	await round_()


# ---- pages

## At the title: a page over it is used, else one of its lines is chosen.
func _at_title() -> void:
	var t := title_page()
	if not t:
		watch.wrong("no game and no title")
		_begin()
		return
	if t.above:
		await _press_page(t, null)
		return
	var line: int = one_of([0, 0, 1, 2, 2, 3])
	if not t.list.texts[line][2]:
		line = 1
	act("title: " + str(t.list.texts[line][0]))
	t.list.at = line
	await tap("cross")
	await round_(3)


## The page that lies above all others over this one.
static func topmost(p: PortPage) -> PortPage:
	while p.above:
		p = p.above
	return p


## A page over the field gets the buttons.
func _at_page(f: PortField) -> void:
	await _press_page(f.page, f)


## One press on whatever page lies on top. After some of them only circle, and then it has to close.
func _press_page(whole: PortPage, _f: PortField) -> void:
	var p := topmost(whole)
	if whole.get_instance_id() != _page_was:
		_page_was = whole.get_instance_id()
		_pages_open = dice.randi() % PAGE_PRESSES
	_pages_open += 1
	watch.page(p)
	if p is PortPause and _pages_open > 4 or p is PortMakeRoomPage:
		await tap("start" if p is PortPause else "cross")
		return
	var b: String = one_of(["up", "down", "down", "left", "right", "cross", "cross", "cross", "circle", "L1", "R1", "L2", "R2", "square", "select", "triangle", "start"])
	if _pages_open <= PAGE_PRESSES:
		_leaves_since = Engine.get_process_frames()
	else:
		b = "circle"
		if p is PortQuestion and _pages_open % 7 == 0:       # some questions want an answer
			b = "cross"
		if _pages_open > PAGE_PRESSES + LEAVES_BY and Engine.get_process_frames() - _leaves_since > 200:      # pages go by pictures, and the turbo has up to 16 rounds in one
			watch.wrong("a page does not close: " + PortHuntWatch.name_of(p), ": %s" % [[p._fade, p._leaving, p._go, p.is_processing()] if p is PortMap else p.list.texts if p.list else []])
			whole.close(null)
			return
	if b == "cross" and _would_quit(p):
		b = "circle"
	var line := ""
	if b == "cross" and p.list and p.list.texts and p.list.at < p.list.texts.size():
		line = " on \"%s\"" % str(p.list.texts[p.list.at][0]).left(40)
	act("%s: %s%s" % [PortHuntWatch.name_of(p), b, line])
	if chance(5):
		await _mash_page(p)
	else:
		await tap(b, 1 if chance(93) else 16)                # held so long a direction comes again


## Two buttons in the same moment, but nothing that would end the program.
func _mash_page(p: PortPage) -> void:
	var two := [one_of(["circle", "triangle", "square", "start"]), one_of(["L1", "R1", "select", "up", "down", "circle"])]
	if not _would_quit(p):
		two.append("cross")
	act("at once " + ", ".join(two))
	for b: String in two:
		_button(b, true)
	await round_()
	for b: String in two:
		_button(b, false)
	await round_()


## The one thing it must not do: end the program.
func _would_quit(p: PortPage) -> bool:
	return p.list and p.list.at < p.list.texts.size() and str(p.list.texts[p.list.at][0]).begins_with("Quit") and not p is PortMenu


# ---- while others have him

## Words are up: chooses among answers, then goes on or presses something that should do nothing.
func _listen(f: PortField) -> void:
	var m := f.people.message
	act("a line of %d is up" % m.speaker())
	if m._choices():
		await round_(dice.randi_range(1, 25))
		for i in dice.randi() % 3:
			await tap(one_of(["up", "down"]))
	await tap(one_of(["cross", "cross", "cross", "cross", "circle", "square", "triangle"]))
	await round_(dice.randi_range(0, 6))


## A scene, a door or the night: it waits, and presses something now and then. Of most films it does not see the end.
func _wait(f: PortField) -> void:
	if f.people.show.film and f.people.show.film_at > 90 and chance(20):
		act("the film %d ends" % f.people.show.film)
		f.people.show.end_film()
	if chance(25):
		stick(Vector2.from_angle(dice.randf() * TAU))
	if chance(30):
		await tap(one_of(["cross", "circle", "triangle", "R1", "start" if chance(10) else "cross", "square"]))
	else:
		await round_(dice.randi_range(5, 40))
	stick(Vector2.ZERO)


# ---- while he is free

## Nobody keeps him: one thing by chance, by the weights of _goes. In the first moment in which he may save, one time in four, saved and loaded games are compared at once.
func _free(f: PortField) -> void:
	var now := [f.room.id, f.people.days.last_fight, f.state.flags[0] != 0, f.get_instance_id()]
	if now != _free_was:                                 # behind a door, a fight, a scene: the first moment in which he can save
		_free_was = [now[0], now[1], now[2], now[3]]
		if chance(25):
			await round_(one_of([0, 1, 5, 30]))
			if _still(f):
				await _go_twin(f)
				if field():
					_free_was[3] = field().get_instance_id()
				return
	var sum := 0
	for k: String in _goes:
		sum += _goes[k]
	var n := dice.randi() % sum
	for k: String in _goes:
		n -= _goes[k]
		if n < 0:
			await call("_go_" + k, f)
			return


## Is it still the same game, and has the player him?
func _still(f: PortField) -> bool:
	return is_instance_valid(f) and f == field() and f.may_open_menu()


## The stick for a way in the room, seen from the camera that stands there now.
func _towards(f: PortField, to: Vector3) -> Vector2:
	var look := f.rails.target - f.rails.eye
	var a := atan2(to.x - f.jack.at.x, to.z - f.jack.at.z) - atan2(look.x, look.z)
	return Vector2(sin(a), -cos(a))


## Walks 20 to 150 rounds in one direction and presses the talk button now and then.
func _go_wander(f: PortField) -> void:
	var push: float = one_of([1.0, 1.0, 0.9, 0.6])
	var way := Vector2.from_angle(dice.randf() * TAU) * push
	var long := dice.randi_range(20, 150)
	act("walks %.1f, %.1f for %d rounds" % [way.x, way.y, long])
	var from := f.jack.at
	stick(way)
	for i in long:
		await round_()
		if not _still(f):
			break
		if chance(1):
			await tap("cross")
	stick(Vector2.ZERO)
	if _still(f):
		watch.walked(f, from, long)


## To somebody who is there, then a word or a kick.
func _go_person(f: PortField) -> void:
	var there: Array = f.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor and o.actor.shown and f.people.on_stage(o.id))
	if not there:
		await _go_wander(f)
		return
	there.sort_custom(func(a: PortPeople.One, b: PortPeople.One) -> bool: return a.actor.at.distance_squared_to(f.jack.at) < b.actor.at.distance_squared_to(f.jack.at))
	var one: PortPeople.One = there[mini(dice.randi() % 4, there.size() - 1)]
	var kicks := chance(35)
	act("goes to %d to %s" % [one.id, "kick" if kicks else "talk"])
	for i in 240:
		if not _still(f) or not is_instance_valid(one) or not one.actor or one.actor.at.distance_to(f.jack.at) < (90 if kicks else 130):
			break
		stick(_towards(f, one.actor.at))
		await round_()
	stick(Vector2.ZERO)
	if _still(f):
		await tap("cross" if kicks else "circle")
		if chance(10):
			await _mash()
		await round_(8)


## Through a door: on foot, or put before it if something is in the way.
func _go_door(f: PortField) -> void:
	var doors: Array = f._doors.filter(func(d: Array) -> bool: return f.ground.at_door(int(d[0])).is_finite())
	if not doors:
		await _go_wander(f)
		return
	var door: Array = one_of(doors)
	var to := f.ground.at_door(int(door[0]))
	act("to the door %d (room %s)" % [int(door[0]), door[2]])
	for i in one_of([0, 30, 150]):
		if not _still(f):
			break
		stick(_towards(f, to))
		await round_()
	if _still(f):
		act("is put at the door")
		f.jack.enter(f.ground, to, dice.randf_range(-PI, PI))
		watch.put()
	await round_(20)
	stick(Vector2.ZERO)
	if chance(30):                                       # at once back again
		await round_(35)


## Into any room of the game, by any of its ways in, as a scene or a statue would bring him.
func _go_elsewhere(f: PortField) -> void:
	if not _rooms:
		for id in DirAccess.get_directories_at(data.path_join("rooms")):
			if FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)) and FileAccess.file_exists(data.path_join("scripts/rooms/%s.json" % id)):
				_rooms.append(id)
	var id: String = one_of(_rooms)
	var ways := {}
	for d: Array in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id))).get("doors", []):
		ways[int(d[0])] = true
	if not ways:                                         # a room for fights or films only
		return
	var way: int = one_of([1, 1, 2, 3])
	act("comes to room %s by way %d" % [id, way])
	if not f.enter(id, way):
		watch.wrong("room %s cannot be entered" % id)
	watch.put()
	await round_(10)


## Opens the menu and goes into one of its entries.
func _go_menu(f: PortField) -> void:
	act("triangle")
	await tap("triangle")
	if is_instance_valid(f):                             # not if another game was loaded meanwhile
		await _choose_entry(f, "")


## An entry of the menu, by its name or by chance; in the middle of whatever he was doing.
func _choose_entry(f: PortField, name: String) -> bool:
	var menu := f.page as PortMenu if is_instance_valid(f) else null
	if not menu:
		return false
	var at: int = menu._entries.find(name) if name else dice.randi() % menu._entries.size()
	if at < 0:
		return false
	menu.list.at = at
	menu.list.draw_up()
	act("menu: " + menu._entries[at])
	if menu._entries[at] != "Quit" or chance(15):
		await tap("cross")
	return true


## Opens the map.
func _go_map(_f: PortField) -> void:
	act("R1, the map")
	await tap("R1")


## Holds the game.
func _go_pause(_f: PortField) -> void:
	act("start")
	await tap("start")
	await round_(10)


## Presses everything by chance.
func _go_mash(_f: PortField) -> void:
	await _mash()


## Walks a while with turbo on.
func _go_turbo(f: PortField) -> void:
	act("turbo")
	await tap("R3")
	await _go_wander(f)
	if PortTurbo.on:
		await tap("R3")
	_set_rate()


## Saved into one of its places, sometimes through the menu, sometimes as it stands.
func _go_save(f: PortField) -> void:
	var place := dice.randi_range(1, PLACES)
	act("saves in place %d" % place)
	var error := PortSave.write(place, PortSave.take(f))
	if error:
		watch.wrong("saving: " + error)
		return
	watch.counts.saved += 1


## Loads one of the saved games of this seed; without any it saves one.
func _go_load(f: PortField) -> void:
	var there := range(1, PLACES + 1).filter(func(i: int) -> bool: return PortSave.used(i))
	if not there:
		await _go_save(f)
		return
	var place: int = one_of(there)
	act("loads place %d" % place)
	var d := PortSave.read(place)
	if not d:
		watch.wrong("place %d cannot be read" % place)
		return
	var next := PortSave.go_on(root, d, data, mods, f)
	if not next:
		watch.wrong("place %d cannot be loaded" % place)
		return
	next.set_meta("pages", true)
	watch.loaded(next, d)
	await round_()


## Sleeps until an hour between 5 and 22.
func _go_night(f: PortField) -> void:
	var hour := dice.randi_range(5, 22)
	act("sleeps until %d:00" % hour)
	f.people.days.wake(hour << 8, one_of([0, 1]))         # with 2 the script that orders the night makes it bright again
	await round_(40)


## The clock shortly before a full hour, or before midnight, so that people change what they do.
func _go_late(f: PortField) -> void:
	var hour: int = maxi(f.state.second() / PortState.HOUR, one_of([8, 12, 17, 20, 23]))
	act("the clock: %d:58" % hour)
	f.state.clock = f.state.clock / PortState.DAY * PortState.DAY + hour * PortState.HOUR + 58 * 3600
	watch.clock_put()
	f.people.follow_clock(false)
	await round_(10)


## Opens a shelf, or a shop of somebody who has things to sell; sometimes he sells there himself.
func _go_shop(f: PortField) -> void:
	var sellers: Array = f.state.things.keys().filter(func(n: int) -> bool: return n > 1 and n < 305 and f.state.things[n].size() > 3)
	if chance(20):
		act("a shelf")
		f.people.boxing.emit(dice.randi_range(0, 3), 1, 261, 0)
	elif sellers:
		var by: int = one_of(sellers)
		var buys := chance(65)
		act("a shop: %s %d" % ["buys from" if buys else "sells to", by])
		f._box_page(PortGoods.BUY if buys else PortGoods.SELL, by if buys else f.state.leads, f.state.leads if buys else by, 0)
	await round_(3)


## Somebody comes along or leaves.
## Who comes along: through the rules of the list of friends, four out of all who can be friends, or one leaves.
func _go_party(f: PortField) -> void:
	if f.state.party.size() > 1 and chance(20):
		var who: int = f.state.party[-1][0]
		act("%d leaves the party" % who)
		f.people.days.party(who, 0, false)
		await round_(2)
		return
	if not _friends:
		var path := data.path_join("scripts/friends_order.json")
		for k: String in JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}:
			if int(k) > 1 and PortRecords.of(f.state, data, int(k)):
				_friends.append(int(k))
	if not _friends:
		watch.wrong("party: no friends with records")
		return
	for i in 6:
		PortRecords.set_value(f.state, data, int(one_of(_friends)), PortPartyChoice.FRIEND, 1)
	var c := PortPartyChoice.of(f.state, data)
	for old: int in c.draft.map(func(p: Array) -> int: return p[0]).slice(1):
		if c.can_leave(old):
			c.replace(PortPartyChoice.NOBODY, old)
	var may := c.friends.filter(func(who: int) -> bool: return who > 1 and not c.is_in(who))
	for i in 3:
		if may and c.can_leave(PortPartyChoice.NOBODY):
			var who: int = may.pop_at(dice.randi() % may.size())
			c.replace(who, PortPartyChoice.NOBODY)
	c.apply(f.people.days)
	act("the party: %s" % [f.state.party.map(func(p: Array) -> int: return p[0])])
	await round_(2)


## A game saved now and loaded has to go on as the one that was not: both go on for some seconds without the player, then flags, party, people and the rest are compared.
func _go_twin(f: PortField) -> void:
	act("saves, goes on, loads, goes on")
	var d := PortSave.take(f)
	var dice_were := dice.state
	seed(number * 1000 + rounds)
	await round_(TWINS)
	if not is_instance_valid(f) or f != field():
		return
	var live := watch.course(f)
	var next := PortSave.go_on(root, JSON.parse_string(JSON.stringify(d)), data, mods, f)
	if not next:
		watch.wrong("a game cannot be loaded that was just saved")
		return
	next.set_meta("pages", true)
	watch.loaded(next, JSON.parse_string(JSON.stringify(d)))
	seed(number * 1000 + rounds)
	await round_(TWINS)
	dice.state = dice_were
	if is_instance_valid(next) and next == field():
		watch.same_course(live, watch.course(next))


## Saves in the last round before something begins, and loads in the middle of it: a door, a talk, a page, a scene, a fight, or whatever takes the game out of his hands.
## round_() does both, whatever he is about to do meanwhile; everybody who was there before has to be there afterwards.
func _go_odd(f: PortField) -> void:
	_odd = {save = PortSave.take(f), course = watch.course(f), what = "", wait = one_of([0, 1, 2, 5, 15, 40, 120]), done = false}
	var how: String = one_of(["door", "door", "door", "person", "person", "menu", "map", "fight", "elsewhere"])
	act("saves before and loads in the middle: %s, %d rounds in" % [how, _odd.wait])
	await call("_go_" + how, f)
	for i in 200:
		if _odd.done or not field():
			break
		await round_()
	var had := _odd
	_odd = {}
	stick(Vector2.ZERO)
	if not had.done:
		return
	await round_(30)
	var next := field()
	if next and next.may_open_menu():
		watch.same_course(had.course, watch.course(next))


## One round of it. Saving is only possible where the menu can be opened, so the last such round before is taken.
func _odd_round() -> void:
	var f := field()
	if not f or _odd.done:
		return
	if not _odd.what:
		if f.may_open_menu() and not f.page:
			_odd.save = PortSave.take(f)
			_odd.course = watch.course(f)
			return
		_odd.what = "a fight" if f.fight or f.people.days.fighting else "a page" if f.page else "a talk" if f.people.message.up else "a scene" if f.state.flags[0] else "a door" if f._busy else "something else"
	if _odd.wait > 0:
		_odd.wait -= 1
		return
	_odd.done = true
	act("loads in the middle of " + _odd.what)
	watch.odd(_odd.what)
	var d: Dictionary = JSON.parse_string(JSON.stringify(_odd.save))
	var next := PortSave.go_on(root, d, data, mods, f)
	if not next:
		watch.wrong("a game saved right before %s cannot be loaded" % _odd.what)
		return
	next.set_meta("pages", true)
	watch.loaded(next, d)


## Opens the map of a travel statue with a few places found.
func _go_statue(f: PortField) -> void:
	act("the map of a statue")
	for i in 6:
		f.state.flags[PortMap.FOUND + dice.randi_range(1, 20)] = 1
	f._travel_page(1)
	await round_(2)


## Things and money, so that there is something to put on, use, sell and lose.
func _go_gift(f: PortField) -> void:
	for i in 5:
		var n := int(PortMenu.things_of(data).things.keys()[dice.randi() % PortMenu.things_of(data).things.size()])
		var many: int = one_of([1, 2, 99])
		act("gets %d of thing %d" % [many, n])
		PortBag.add(f.state, data, 1, n, many)
	PortRecords.set_value(f.state, data, 1, 0x06, dice.randi() % 100000)
	await round_()


# ---- fights

## One against somebody by chance, as the scripts would order it.
func _go_fight(f: PortField) -> void:
	var days := f.people.days
	days.back = f.people.room
	var room: String = one_of(FIGHT_ROOMS)
	days.fight = {room = room.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = one_of([PortFightEnd.USUAL, PortFightEnd.WILD])}
	var who := []
	for i in dice.randi_range(1, 4):
		who.append(int(one_of(known.fight)))
		days.against(who[-1], i, PackedInt64Array([160 + i, 20, 1]))
	act("a fight in room %s against %s" % [room, who])
	days.fighting = true
	await round_(5)


## One turn in a fight, in the mood chosen for it: the computer plays, all is pressed wildly, one side is made weak, he waits or flees. After two minutes of fighting the enemies are made weak, so that it ends.
func _at_fight(f: PortField) -> void:
	var fight := f.fight
	if fight.get_instance_id() != _mood_for:
		_mood_for = fight.get_instance_id()
		_mood = one_of(["auto", "auto", "wild", "wild", "strong", "weak", "waits", "flees"])
		act("the fight is fought: " + _mood)
	if f.people.message.up:
		await _listen(f)
		return
	if f.showing or f._lost:
		await tap(one_of(["cross", "circle", "triangle", "L1", "start"]))
		await round_(dice.randi_range(1, 20))
		return
	if _mood == "strong" or watch.fight_for > 7200:          # the tester's hand: it is to end some time
		for o in fight.fighters:
			if o.side and int(o.values.record["hp"]) > 1:
				o.values.record["hp"] = 1
	if _mood == "weak" and chance(5):
		for o in fight.fighters:
			if o.side == 0:
				o.values.record["hp"] = 1
	if _mood == "flees" and chance(5):
		act("flees")
		if not fight.end.flee(fight, 0):
			_mood = "wild"
	if chance(6):
		_full(f)
	if chance(4):
		await _in_fight_page(f)
		return
	if chance(5):
		await _mash()
		return
	if _mood == "waits" and watch.fight_for < 1500:
		await round_(20)
		return
	if _mood == "auto" and chance(20):
		act("the computer leads")
		_button("select", true)
		await round_(60)
		_button("select", false)
	await _strike(f)


## The gauge is full and he can do everything: a volty attack of whoever is led, or a link of all.
func _full(f: PortField) -> void:
	var fight := f.fight
	if not fight or not fight.led or fight.blast:
		return
	var me := fight.led.actor as PortFighter
	me.gauge = 100
	if chance(50):
		for i in range(1, 5):
			f.state.flags[PortVolty.LEARNED + i] = 1
		me.volty.points = 100
		me.asks_blast = me.target != null
		me.could_blast = PortBlast.possible(me)
		act("a volty attack of %d" % fight.led.id)
	else:
		var n := dice.randi_range(1, 10)
		var began := fight.links.begin(me, n, fight.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor))
		act("link %d of %d: %s" % [n, fight.led.id, began])
		if began:
			watch.counts.links += 1


## Goes towards the nearest enemy and strikes, casts, guards or presses another button.
func _strike(f: PortField) -> void:
	var fight := f.fight
	if not fight:                                        # it has just ended
		return
	var me := fight.led.actor if fight.led else null
	var best := Vector3.INF
	for o in fight.fighters:
		if me and o.side != fight.led.side and o.actor.shown and not (o.actor as PortFighter).defeated and o.actor.at.distance_to(me.at) < best.distance_to(me.at):
			best = o.actor.at
	if best.is_finite() and chance(80):
		var a := atan2(best.x - me.at.x, best.z - me.at.z) - (fight.angle + PI)
		stick(Vector2(sin(a), -cos(a)))
	else:
		stick(Vector2.from_angle(dice.randf() * TAU))
	await round_(dice.randi_range(3, 20))
	if not is_instance_valid(f) or not f.fight:
		stick(Vector2.ZERO)
		return
	stick(Vector2.ZERO)
	var b: String = one_of(["circle", "circle", "circle", "circle", "circle", "square", "cross", "cross", "R1", "L3", "R3", "L2", "R2", "left", "right", "up", "down"])
	if b == "circle":
		for i in dice.randi_range(1, 5):
			await tap(b)
			await round_(dice.randi_range(2, 14))
	else:
		await tap(b, one_of([1, 2, 20, 45]))


## Opens one of the pages a fight has.
func _in_fight_page(f: PortField) -> void:
	var b: String = one_of(["triangle", "L1", "L1", "start"])
	act("in the fight: " + b)
	await tap(b)
	if is_instance_valid(f) and f.page is PortMenu:
		await _choose_entry(f, "")
