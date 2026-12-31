extends SceneTree
## A player who wanders through the game with real presses only (PortByHand), and with nothing but what a player has: he walks to people and doors, talks, kicks, opens pages, fights, answers by chance.
## Asked for is one thing: that he never sits in a dead end, where for a minute nothing changes although he presses everything. hunt.gd looks for more, but puts him places and sets things.
##   --headless --fixed-fps 60 -s port/by_hand_wander.gd -- SEEDS ROUNDS [new | cards | states] [say]        SEEDS: 1-6; the hands change with the seed
## new: a new game by the title; cards: saved games of the original in data/hunt/card; states: those of the story robots in data/hunt. Without a word one after the other.

const FOLDER := "user://by_hand"   # saved games of its own
const PAGE_PRESSES := 30           # so many presses by chance in one page, then he leaves it
const NEAR := 120.0                # so near he talks to somebody
const SHUT := 8                    # so many tries at the doors of a room, then it is told if none let him out
const WAY := 260                   # rounds he walks to one place at most

var dice := RandomNumberGenerator.new()
var p: PortByHand
var data := ""
var mods: Mods
var seen := {rooms = {}, scenes = {}, pages = {}, fights = 0, over = 0}
var _presses := 0                  # in the page that is open
var _page := 0                     # which one that is
var _tried := {}                   # room -> [door, how near he came] for each time he walked to one
var _was := ""                     # the room whose doors he tries
var _left := {}                    # rooms he has left
var _fight: PortFight              # the last one counted


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## All seeds one after the other.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortField.silent = true
	PortSave.folder = FOLDER
	PortSave.cards = data.path_join("hunt/card")
	PortSettings.kept_in = FOLDER + "_settings.json"
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	var seeds := args[0].split("-")
	var most := int(args[1])
	var ends := 0
	for n in range(int(seeds[0]), int(seeds[-1]) + 1):
		dice.seed = n
		seed(n)
		p = PortByHand.of(self, n % 3)
		p.says = "say" in args
		p.dice = dice
		var from: String = ["new", "cards", "states"][n % 3 if n % 9 < 3 else (n + 1) % 3 if n % 9 < 6 else (n + 2) % 3]
		for w: String in ["new", "cards", "states"]:
			if w in args:
				from = w
		seen.merge({rooms = {}, scenes = {}, fights = 0}, true)
		_tried = {}
		_was = ""
		_left = {}
		print("seed %d with the %s, from %s" % [n, PortHands.NAMES[p.hands.sort], _begin(from, n)])
		while p.rounds < most and p.ends.size() < 3:
			PortHuntWatch.bound("seed %d, %s" % [n, p.where()])
			await _one(p.field())
		p.hands.rest()
		for room: String in _tried:                      # no dead end by itself: a door can be shut by the story, or he does not find the way
			if _tried[room].size() >= SHUT and not _left.has(room):
				print("    never left room %s; walked to its doors, how near he came: %s" % [room, _tried[room]])
		ends += p.ends.size() + p.troubles.size()
		print("seed %d: %d rounds, %d questions, %d fights, %d rooms, scenes %s, %d dead ends; at the end %s" % [n, p.rounds, p.asked.size(), seen.fights, seen.rooms.size(), seen.scenes.keys(), p.ends.size(), p.where()])
		for c in root.get_children():
			if c is PortField or c is PortTitle:
				c.queue_free()
		await process_frame
		await process_frame
	print("pages seen: %s" % [seen.pages])
	_over()
	print("by_hand_wander: %d WRONG" % ends)
	OS.kill(OS.get_process_id())


## At the very end, for who builds on this.
func _over() -> void:
	pass


## Puts the title there and, unless it is a new game, a saved game into it. Tells what it was.
func _begin(from: String, n: int) -> String:
	var title := PortTitle.open(root, data, mods)
	var d := {}
	var called := from
	if from == "cards":
		var all := PortSaveOriginal.files(PortSave.cards)
		if all:
			var one: Variant = all[n / 3 % all.size()]
			d = PortSaveOriginal.read(one, data)
			called += " %s" % [one]
	elif from == "states":
		var all := Array(DirAccess.get_files_at(data.path_join("hunt"))).filter(func(one: String) -> bool:      # not those in the middle of a scene: nobody can save there
			return (JSON.parse_string(FileAccess.get_file_as_string(data.path_join("hunt").path_join(one))) as Dictionary).get("playing", []).is_empty())
		if all:
			var one: String = all[dice.randi() % all.size()]
			d = PortHuntWatch.of_robot(data.path_join("hunt").path_join(one), data)
			called += " " + one
	if d:
		title._go_on(JSON.parse_string(JSON.stringify(d)))
	return called


## By this chance in 100.
func _chance(percent: int) -> bool:
	return dice.randi() % 100 < percent


## The next thing he does.
func _one(f: PortField) -> void:
	var on := p.page()
	if on:
		await _in_page(on)
		return
	if not f:
		await p.round_(5)
		return
	if f.room:
		seen.rooms[f.room.id] = true
	if _was and f.room and f.room.id != _was:            # the picture of a door takes its time: seen at the next thing he does
		_left[_was] = true
	seen.scenes[f.people.scene] = true
	if f.fight and f.fight != _fight:
		_fight = f.fight
		seen.fights += 1
	if f.may_open_menu():
		if p.still_for() > PortByHand.DEAD_END / 3:
			await p.anything()
		else:
			await _free(f)
	else:
		await p.goes_on()


## Any button in a page, and after a while out of it. The one thing he must not do is to end the program.
func _in_page(on: PortPage) -> void:
	var name_of := (on.get_script() as Script).get_global_name() as String
	seen.pages[name_of] = seen.pages.get(name_of, 0) + 1
	if on is PortTitle:
		await p.picks(on, 0 if on.list.texts[0][2] and _chance(50) else 1)
		await p.round_(30)
		return
	if on.get_instance_id() != _page:
		_page = on.get_instance_id()
		_presses = dice.randi() % PAGE_PRESSES
	_presses += 1
	var b: String = ["up", "down", "down", "left", "right", "cross", "cross", "cross", "circle", "L1", "R1", "L2", "R2", "square", "select", "triangle", "start"][dice.randi() % 17]
	if _presses > PAGE_PRESSES:
		b = "cross" if on is PortQuestion or on is PortMakeRoomPage or _presses % 5 == 0 else "circle"
	if b == "cross" and on.list and on.list.at < on.list.texts.size():
		var line := str(on.list.texts[on.list.at][0])
		if on is PortQuestion and (line.begins_with("Quit") or line.begins_with("Back to the title")):
			b = "circle"
		elif on is PortMenu and line == "Quit" and _presses > PAGE_PRESSES:
			b = "circle"
	if b in PortPad.WAYS:
		await p.point(b)
	else:
		await p.tap(b)


## Free: to somebody, through a door, anywhere, or a page.
func _free(f: PortField) -> void:
	var what := dice.randi() % 100
	if what < 35:
		var there: Array = f.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor and o.actor.shown and f.people.on_stage(o.id))
		if there:
			var one: PortPeople.One = there[dice.randi() % there.size()]
			await _walks(f, func() -> Vector3: return one.actor.at if is_instance_valid(one) and one.actor else Vector3.INF, NEAR)
			await p.tap("cross" if _chance(25) else "circle")
			await p.round_(10)
			return
	if what < 75:
		var doors: Array = f._doors.map(func(d: Array) -> Vector3: return f.ground.at_door(int(d[0]))).filter(func(at: Vector3) -> bool: return at.is_finite())
		if doors:
			var n := dice.randi() % doors.size()
			var to: Vector3 = doors[n]
			var room: String = f.room.id
			_was = room
			await _walks(f, func() -> Vector3: return to, 10.0)
			var away := roundi(Vector2(to.x - f.jack.at.x, to.z - f.jack.at.z).length()) if is_instance_valid(f) else -1
			await _opens(f, room)
			await p.round_(20)
			_tried.get_or_add(room, []).append([n, away])
			return
	if what < 90:
		var way := Vector2.from_angle(dice.randf() * TAU)
		p.hands.walk(way)
		await p.round_(dice.randi_range(20, 150))
		p.hands.walk(Vector2.ZERO)
		return
	await p.tap(["triangle", "R1", "start", "circle", "cross", "triangle"][dice.randi() % 6])


## Most doors ask for circle from somebody who looks at them (door scripts of the rooms): he turns about in front of it and presses.
func _opens(f: PortField, room: String) -> void:
	var from := dice.randf() * TAU
	for i in 8:
		await p.round_(4)
		if not is_instance_valid(f) or not f.may_open_menu() or f.room.id != room:
			break
		p.hands.walk(Vector2.from_angle(from + i * TAU / 8))
		await p.round_(3)
		p.hands.walk(Vector2.ZERO)
		await p.tap("circle", 2)


## Walks there while he is free; where he makes no way he goes round to the side for a moment.
func _walks(f: PortField, to: Callable, near: float) -> void:
	var was := f.jack.at
	for i in WAY:
		if not is_instance_valid(f) or not f.may_open_menu():
			break
		var there: Vector3 = to.call()
		if not there.is_finite() or Vector2(there.x - f.jack.at.x, there.z - f.jack.at.z).length() < near:
			break
		var look := f.rails.target - f.rails.eye
		var a := atan2(there.x - f.jack.at.x, there.z - f.jack.at.z) - atan2(look.x, look.z)
		if i % 40 == 39:
			if f.jack.at.distance_to(was) < 30:
				p.hands.walk(Vector2(sin(a), -cos(a)).rotated(PI / 2 if _chance(50) else -PI / 2))
				await p.round_(25)
			was = f.jack.at
		p.hands.walk(Vector2(sin(a), -cos(a)))
		await p.round_()
	p.hands.walk(Vector2.ZERO)
