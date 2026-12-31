class_name PortStutterCheck
extends SceneTree
## Where does the picture stand still in real play? One way through the game with real presses (PortByHand), as fast as it goes for a player: through doors, a talk with live portraits, a creature he runs
## into, a fight with a spell and a volty attack, the result, pages of the menu. Every picture that comes later than SLOW after the one before is told, with where its time went and what was new in it.
##   --rendering-driver opengl3 -s port/stutter_check.gd -- [file=WHERE.json] [slow=20]      without --fixed-fps
## The time between pictures holds what other programs make the graphics card wait; "ours" (rules, poses, freeing, what the drawing is told) does not. Only what comes back in the same place is a finding.

const SLOW := 20.0                 # ms
const DOORS := ["a5", "a4", "106"]      # rooms he goes to one after the other; in the last he talks
const WILD := "2"                  # a room with creatures
const CREATURE := 1009             # and one of them that can be fought
const MAGE := 47                   # who goes with him and can cast
const PAGES := ["Status", "Items", "Friends", "Settings"]      # pages of the menu he looks into

## The game with a clock at everything it does in a round and before a picture.
class Timed:
	extends PortField
	var spans := {}                  # what -> ms since the last picture

	## Adds the time since `from` to what is called so.
	func _add(what: String, from: int) -> void:
		spans[what] = spans.get(what, 0.0) + (Time.get_ticks_usec() - from) / 1000.0

	## The round.
	func _physics_process(d: float) -> void:
		var t := Time.get_ticks_usec()
		super(d)
		_add("round", t)

	## What is worked out before a picture.
	func _process(d: float) -> void:
		var t := Time.get_ticks_usec()
		super(d)
		_add("pose", t)

	## Another room.
	func enter(id: String, way_in: int, at := [], ordered := false) -> bool:
		var t := Time.get_ticks_usec()
		var there := super(id, way_in, at, ordered)
		_add("enter", t)
		return there

	## The fight is set up.
	func _begin_fight() -> bool:
		var t := Time.get_ticks_usec()
		var began := super()
		_add("begin fight", t)
		return began

	## And taken down.
	func _leave_fight() -> void:
		var t := Time.get_ticks_usec()
		super()
		_add("leave fight", t)

	## A page is put in.
	func _show_page(p: PortPage, then := Callable()) -> void:
		var t := Time.get_ticks_usec()
		super(p, then)
		_add("show page", t)

	## What follows the rules of a round.
	func _round_done() -> void:
		var t := Time.get_ticks_usec()
		super()
		_add("round done", t)

	## What of the room depends on where the camera is.
	func look_round() -> void:
		var t := Time.get_ticks_usec()
		super()
		_add("look round", t)

## Tells when the presses of a round are done with and the rules begin.
class First:
	extends Node
	var from := 0                    # end of the hand-over of this round
	var took := 0.0                  # ms of all presses since the last picture

	## Its turn among all others.
	func _init() -> void:
		process_physics_priority = -(1 << 20)

	## The rules begin now.
	func _physics_process(_d: float) -> void:
		took += (Time.get_ticks_usec() - from) / 1000.0

## Tells when all others are done with their work before a picture.
class Last:
	extends Node
	var at := 0

	## Its turn among all others.
	func _init() -> void:
		process_priority = 1 << 20

	## All others are done now.
	func _process(_d: float) -> void:
		at = Time.get_ticks_usec()

var p: PortByHand
var f: Timed
var part := "start"                # what he is doing
var slow := []                     # {part, ms, where the time went, news}, one for each late picture
var parts := {}                    # part -> [pictures, ms of all, late ones, longest]
var _told: Array[String] = []      # said at the end: writing one line takes 27 ms when the output goes into a file
var _limit := SLOW
var _last := Last.new()
var _first := First.new()
var _began := 0                    # of this picture
var _pre := 0
var _post := 0
var _rounds_from := 0              # when the first round of this picture began
var _had: Array = []
var _on := false


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## The whole way.
func _go() -> void:
	var file := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("file="):
			file = a.substr(5)
		elif a.begins_with("slow="):
			_limit = float(a.substr(5))
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	PortField.silent = true
	PortVeil.tried = true
	PortFightZoom.wanted = true
	PortKnown.order_game(data)                           # as while the title stands
	PortStock.order_names(data)
	PortWarm.begin()
	while PortWarm.working:
		await process_frame
	seed(1)
	root.add_child(_last)
	root.add_child(_first)
	process_frame.connect(_picture)
	physics_frame.connect(_hands_over)
	RenderingServer.frame_pre_draw.connect(func() -> void: _pre = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void: _post = Time.get_ticks_usec())
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	f = Timed.new()
	f.fights = true
	f.state.clock = 12 * PortState.HOUR
	root.add_child(f)
	f.set_meta("pages", true)
	if not f.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		print("WRONG: the room does not open")
		OS.kill(OS.get_process_id())
		return
	f.hand_out()
	f.state.party.assign([[1, false]])
	p = PortByHand.of(self, PortHands.STICK)
	await p.round_(120)
	_on = true
	for id: String in DOORS:
		await _door(id)
	await _talk()
	await _page_after_page()
	await _meets(data)
	if f.fight:
		await _fight()
	await _door("a5")
	_on = false
	_tell(file)
	OS.kill(OS.get_process_id())


## Before the first round of a picture: what other threads have made is handed to the graphics card now, so that it does not count for the first call that speaks to the drawing.
func _hands_over() -> void:
	var from := Time.get_ticks_usec()
	if not _rounds_from:
		_rounds_from = from
	RenderingServer.force_sync()
	if f:
		f._add("handing over", from)
	_first.from = Time.get_ticks_usec()


## Once a picture: how long the last one took and where. News are counted, not looked for by name, so that it costs little.
func _picture() -> void:
	var now := Time.get_ticks_usec()
	var have := [PortMoves._read.size(), PortStock._bodies.size(), PortStock._tasks.size(), f.people.sound._streams.size() if f and f.people else 0, PortKnown._all.size(),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1024), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1024)]
	if _on and _began:
		var ms := (now - _began) / 1000.0
		var t: Array = parts.get_or_add(part, [0, 0.0, 0, 0.0])
		t[0] += 1
		t[1] += ms
		t[3] = maxf(t[3], ms)
		if ms > _limit:
			t[2] += 1
			var went := {}
			for k: String in f.spans:
				if f.spans[k] >= 0.5:
					went[k] = snappedf(f.spans[k], 0.1)
			went["waiting"] = snappedf(((_rounds_from if _rounds_from else now) - _post) / 1000.0, 0.1)      # from the last drawing to the next round: for the graphics card, and to keep 60 a second
			went["rounds"] = snappedf((now - _rounds_from) / 1000.0 if _rounds_from else 0.0, 0.1)      # with everything else that has one
			went["presses"] = snappedf(_first.took, 0.1)      # what a press sets going: pages are built in it
			went["poses"] = snappedf((_last.at - _began) / 1000.0, 0.1)      # the same
			went["freeing"] = snappedf(maxf(_pre - _last.at, 0) / 1000.0, 0.1)      # deferred calls and nodes that go
			went["drawing"] = snappedf(maxf(_post - _pre, 0) / 1000.0, 0.1)
			went["of it told"] = snappedf(RenderingServer.get_frame_setup_time_cpu() + RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()), 0.1)
			went["card"] = snappedf(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()), 0.1)
			var news := {}
			for i in have.size():
				if _had and have[i] != _had[i]:
					news[["movements", "figures", "tasks", "noises", "tables", "nodes", "pictures KB", "meshes KB"][i]] = have[i] - _had[i]
			for all: Array in [["read", PortStock._bodies.keys()], ["table", PortKnown._all.keys()]]:
				var more: Array = all[1].slice(-3) if have[1 if all[0] == "read" else 4] > _had[1 if all[0] == "read" else 4] else []
				if more:
					news[all[0]] = str(more[-1]).get_file().left(40)
			var veils := f.find_children("*", "PortVeil", true, false)
			if veils:
				news["fade"] = snappedf(veils[-1]._sheet.modulate.a, 0.01)
			slow.append({part = part, round = p.rounds, room = f.room.id, dark = snappedf(f.people.dark, 0.01), ms = snappedf(ms, 0.1), went = went, news = news})
	if f:
		f.spans.clear()
	_had = have
	_rounds_from = 0
	_first.took = 0
	_began = now


## Through a door: the last steps towards it are those of the door itself.
func _door(id: String) -> void:
	part = "door to " + id
	while not f.may_open_menu() and p.rounds < 100000:
		await p.goes_on()
	await p.round_(60)                                   # as if he walked up to it
	f._through(id, 1)
	for i in 600:
		if f.room.id == id:
			break
		await p.round_()
	part = "room " + id
	await p.round_(60)
	for i in 1200:                                       # a scene at the door
		if f.may_open_menu():
			break
		await p.goes_on()
	await p.round_(200)                                  # what lies behind its doors is read


## Talks to the first three people here who let themselves be talked to.
func _talk() -> void:
	part = "talk"
	var many := 0
	var done := {}
	for k in 12:
		for one: PortPeople.One in f.people.ones.values():
			if many >= 3 or done.has(one.id) or not one.actor or one.id == 1 or one.id > 1000 or not f.may_open_menu():
				continue
			done[one.id] = true
			var by := false
			for i in 8:
				var way: float = one.actor.heading + i * PI / 4
				f.jack.enter(f.ground, one.actor.at + Vector3(sin(way), 0, cos(way)) * 130, way + PI)
				await p.round_(2)
				by = f.people.whom_to_talk_to() == one
				if by:
					break
			if not by:
				continue
			await p.tap("circle")
			await p.round_(20)
			if f.people.message.up:
				many += 1
			for i in 60:
				if f.may_open_menu():
					break
				await p.round_(20)
				await p.goes_on()
		await p.round_(20)
	_told.append("talked to %d people of %s" % [many, f.room.id])


## Opens the menu and looks into some of its pages, then the map.
func _page_after_page() -> void:
	part = "menu"
	await p.tap("triangle")
	await p.round_(60)
	for name_of: String in PAGES:
		var menu := p.page()                             # made anew each time one comes back to it
		if not menu:
			break
		part = "menu, " + name_of
		var there := await p.picks(menu, p.line_of(menu, name_of))
		if name_of == "Status":                          # whose
			await p.round_(30)
			there = await p.picks(menu, 0)
		await p.round_(60)
		_told.append("%s: %s, %s" % [part, there, p.where().left(60)])
		for i in 6:
			if p.page() is PortMenu and p.line_of(p.page(), "Items") >= 0:
				break
			await p.leaves(p.page())
			await p.round_(40)
	part = "menu"
	for i in 6:
		if not p.page():
			break
		await p.leaves(p.page())
		await p.round_(40)


## Goes where creatures are and runs into one until the fight begins.
func _meets(data: String) -> void:
	f.state.party.append([MAGE, false])
	for n in range(1, 5):
		f.state.flags[PortVolty.LEARNED + n] = 1
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/rooms/%s.json" % WILD)))
	for words: Array in all.values():                    # what has to have happened for its creatures to fight
		for c: Array in PortFightsCheck.commands(words):
			if c[0] == PortFightsCheck.MARK and c[1]:
				f.state.flags[int(c[1][0]) & 0xffff] = 1
	await _door(WILD)
	part = "runs into it"
	for again in 5:
		for one: PortPeople.One in f.people.ones.values():
			if f.fight:
				break
			if not one.actor is PortBeast or one.id & 0xffff != CREATURE:
				continue
			for i in 600:
				if f.fight or not one.actor or not is_instance_valid(one.actor):
					break
				if i % 90 == 0 and f.may_open_menu():        # before it again: it may have gone another way
					f.jack.enter(f.ground, one.actor.at + Vector3(sin(one.actor.heading), 0, cos(one.actor.heading)) * 250, one.actor.heading + PI)
				if f.may_open_menu():
					var look := f.rails.target - f.rails.eye
					var a := atan2(one.actor.at.x - f.jack.at.x, one.actor.at.z - f.jack.at.z) - atan2(look.x, look.z)
					p.hands.walk(Vector2(sin(a), -cos(a)))
					if i % 60 == 59:
						await p.tap("square")                # a kick, where touching is not enough
				await p.round_()
			p.hands.walk(Vector2.ZERO)
	_told.append("the fight has begun: %s" % [f.fight != null])


## The fight: blows until somebody has cast a spell, the volty attack, the end and the result.
func _fight() -> void:
	part = "fight begins"
	for i in 600:
		if not is_instance_valid(f.zoom) and f.fight.led and (f.fight.led.actor as PortFighter).state() in [1, 2]:
			break
		await p.round_()
	await p.round_(60)
	part = "fight"
	for i in 40:
		_last_long(9000)
		await p.goes_on()
	part = "spell"
	(f.fight.led.actor as PortFighter).volty.put(PortAhead.NEARLY_FULL + 10)      # his gauge fills while one fights: from here on the film of his attack is read
	var foe: PortFighter = f.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != f.fight.led.side)[0].actor
	var mage := p.finds(f.fight, MAGE, 0)
	var calls := false
	for i in 600:
		_last_long(9000)
		mage.target = foe
		calls = calls or mage.spell.big(mage, 1, foe)
		if calls:
			break
		await p.round_()
	for i in 420:
		_last_long(9000)
		await p.round_()
	_told.append("a spell: called %s, cast %d" % [calls, mage.spell.cast])
	part = "volty"
	for i in 60:
		if not f.fight or f.fight.blast:
			break
		_last_long(9000)
		(f.fight.led.actor as PortFighter).volty.put(PortVolty.FULL)
		p.hands.button("square", true)
		p.hands.button("cross", true)
		await p.round_(20)
		p.hands.button("square", false)
		p.hands.button("cross", false)
		await p.round_(10)
	_told.append("volty: %s" % [f.fight != null and f.fight.blast != null])
	for i in 200:
		if f.fight and f.fight.blast:
			_weak()
			await p.round_()
	for i in 6000:
		if not f.fight or not f.fight.blast:
			break
		await p.round_()
	part = "last blows"
	for i in 200:
		if not f.fight or f.showing:
			break
		_weak()
		await p.goes_on()
	part = "victory"
	await p.round_(240)
	for i in 400:
		if not f.fight and not f.showing:
			break
		await p.goes_on()
	part = "back"
	await p.round_(120)


## The next blow is enough for each opponent.
func _weak() -> void:
	for o in f.fight.fighters if f.fight else []:
		if o.side != f.fight.led.side and not o.actor.defeated:
			o.values.record["hp"] = mini(int(o.values.record["hp"]), 1)


## Everybody lasts until the end is wanted.
func _last_long(hp: int) -> void:
	for o in f.fight.fighters if f.fight else []:
		if not o.actor.defeated:
			o.values.record["hp"] = hp
			o.values.bonus["hp"] = hp


## Prints both lists; file: the same for a comparison.
func _tell(file: String) -> void:
	for s in _told:
		print(s)
	for s: Dictionary in slow:
		print("%5.1f ms  %s, round %d, room %s, dark %.2f: %s; new %s" % [s.ms, s.part, s.round, s.room, s.dark, s.went, s.news])
	var all := 0
	for k: String in parts:
		all += parts[k][2]
		print("%-16s %5d pictures, middle of all %.1f ms, late %d, longest %.1f" % [k, parts[k][0], parts[k][1] / parts[k][0], parts[k][2], parts[k][3]])
	if file:
		FileAccess.open(file, FileAccess.WRITE).store_string(JSON.stringify({slow = slow, parts = parts}))
	print("stutter_check: %d late pictures" % all)
