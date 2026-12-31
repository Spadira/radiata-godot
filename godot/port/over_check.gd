extends SceneTree
## What comes behind a fight:  -s port/over_check.gd            (no pictures; about 20 s)
## 1 a fight against creatures is lost: game over, title. 2 a duel is lost: scene 805 speaks, the story goes on with 1 HP. 3 the three lessons begin, every topic that is
## there ends, and the next scene follows.

const KNOWN := {                   # commands of the scripts beside a fight that may do nothing -> why
	"50/0a: camera": "the camera of the fight is the one that is wanted",
	"55/00: camera": "what the camera follows is the same as in every fight",
	"55/01: camera": "the same; the game over has it from _orbit",
	"59/20: camera": "the opening of the view is the one of every fight",
	"4f/c0: passed over 4f": "walls before the leader let the view through in every fight",
	"68/02: unknown": "the second kind of after-image, docs/known-faults.md",
}

var field: PortField  # the game that runs
var wrong := 0  # how many tests failed
var _cases := 0                    # and how many were tried
var ignored := {}                  # commands that did nothing while a fight ran -> how often
var title := false  # the game has asked for the title


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	_cases += 1
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## A new game in a field of its own, without figures and moved by hand, round by round. Notes when the title is asked for.
func _new() -> void:
	if field:
		field.free()
	title = false
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.ended.connect(func() -> void: title = true)
	field.hand_out()


## Orders a fight against three creatures. rules: of PortFightEnd, then: scene and script behind it.
func _fight(rules: Array, then: Array) -> void:
	var days := field.people.days
	days.back = field.people.room
	field.state.after = then
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = rules, order = []}
	for i in 3:
		days.against(1023, i, PackedInt64Array([160 + i, 20, 1]))
	days.fighting = true


## Rounds until `until` is true, with the button every half second. choose: which answer. -1 = never.
func _until(until: Callable, most: int, choose := 0) -> int:
	for i in most:
		if until.call():
			return i
		if i % 30 == 29:
			if field.fight:
				field.fight.strike = true
				field._on = field.people.message.up
				if field.showing:
					field._talk = true
			else:
				field._talk = true
			var m := field.people.message
			if choose and m.up and m._choices():
				m._choice = choose if m._choices() > 2 else 1      # yes
		var in_it := {}
		PortPeople.ignored = in_it if field.fight else null
		field._physics_process(1.0 / 60)
		if field.fight:                                  # films and rooms are not asked about, not even in the round that leads back to them
			for n: String in in_it:
				ignored[n] = ignored.get(n, 0) + in_it[n]
	return -1


## The leader has 1 HP and no defence and may do nothing: the next hit defeats him.
func _fall() -> void:
	(field.fight.led.actor as PortFighter).values.record["hp"] = 1
	field.fight.led.values.record["def"] = 0
	field.fight.forbidden = 0xffff                       # he only stands there


## Which command it was, without its place: "2f/01: nobody there".
func _kind(of: String) -> String:
	return of.left(5) + of.substr(of.rfind(":"))


## The check from the first step to the last; it ends the program itself. Arguments: "hp" stops before the lessons, "513:1" tries only that topic of that lesson, "auto" only the lessons with auto battle chosen.
func _go() -> void:
	await process_frame
	_new()
	_fight(PortFightEnd.WILD, [0, 0])
	_until(func() -> bool: return field.fight != null, 10)
	_fall()
	var n := _until(func() -> bool: return field._lost, 3000)
	_say(n > 0, "a creature defeats him after %d rounds" % n)
	n = _until(func() -> bool: return title, 1000)
	_say(n >= 120, "the title comes %d rounds later" % n)

	_new()
	field.state.vars[65] = 0
	_fight(PortFightEnd.USUAL, [805, 1])
	_until(func() -> bool: return field.fight != null, 10)
	_fall()
	n = _until(func() -> bool: return not field.fight, 3000)
	_say(n > 0 and field.people.days.last_fight == 0x205, "a duel is lost after %d rounds, result %x" % [n, field.people.days.last_fight])
	_say(field.people.scene == 805, "scene 805 begins")
	n = _until(func() -> bool: return field.people.scripts.running(1, -1) == null and not field.state.flags[0], 1500)
	_say(n >= 0 and not title, "and gives him back after %d rounds, with %d HP" % [n, PortRecords.of(field.state, field.data, 1)["hp"]])

	_new()                                               # what a fight has cost stays, until he has slept
	var r := PortRecords.of(field.state, field.data, 1)
	r["level"] = 60                                      # no level more, which would heal him
	r["experience"] = 0
	_fight(PortFightEnd.WILD, [0, 0])
	_until(func() -> bool: return field.fight != null, 10)
	field.fight.led.values.record["hp"] = 33
	field._talk = true                                   # T: it counts as won
	n = _until(func() -> bool: return not field.fight, 2000)
	_say(n >= 0 and int(PortRecords.of(field.state, field.data, 1)["hp"]) == 33 and field.people.value(1, 0) == 33, "after the fight he has %d HP; a script reads %d of %d" % [r["hp"], field.people.value(1, 0), field.people.value(1, 1)])
	field.enter("2f2", 1)                                 # where his bed is
	_until(func() -> bool: return field.people.room == 0x2f2 and field._alone == 0, 100)
	field.state.party = [[1, false]]
	field.people.play_scene(800, 5)
	n = _until(func() -> bool: return field.people.scripts.running(1, -1) == null and not field.state.flags[0], 6000, 2)      # to bed, not to the save
	_say(n >= 0 and field.people.value(1, 0) == field.people.value(1, 1), "after a night (scene 800.5, %d rounds) %d of %d" % [n, field.people.value(1, 0), field.people.value(1, 1)])

	_new()
	field.people.play_scene(808, 1)
	n = _until(func() -> bool: return title, 20000, 1)
	_say(n > 0, "the last scene, 808.1, leads to the title after %d rounds" % n)

	var only := OS.get_cmdline_user_args()
	if only.has("hp"):
		_end()
		return
	for x: Array in [[500, 7, 6, 8], [506, 14, 2, 18], [513, 8, 3, 9]]:
		for topic in range(0, x[2]):
			if only and not only.has("%d:%d" % [x[0], topic]):
				continue
			_new()
			_order_of(x[0], x[1])
			n = _until(func() -> bool: return field.fight_scene != null, 10)
			_say(n >= 0, "%d.%d topic %d: the lesson begins after %d rounds, against %s" % [x[0], x[1], topic, n, field.fight.fighters.map(func(f: PortFight.Fighter) -> int: return f.id) if field.fight else []])
			if n < 0:
				continue
			_topic(x[0], x[1], topic, x[2], x[3])
	for x: Array in [[500, 7, 6, 8], [506, 14, 2, 18], [513, 8, 3, 9]]:      # the same with "Battle control: Auto", and somebody who tries to give the lead away
		if only and not only.has("auto"):
			break
		_new()
		var was: int = PortSettings.now.battle
		PortSettings.now.battle = 1
		_order_of(x[0], x[1])
		_until(func() -> bool: return field.fight_scene != null, 10)
		var p := field.fight.played
		p.shoulder = 1
		field._physics_process(1.0 / 60)
		_say(not p.auto and not p.away(), "%d.%d with auto battle chosen: he leads by hand all the same" % [x[0], x[1]])
		_topic(x[0], x[1], 1, x[2], x[3])
		PortSettings.now.battle = was
	_end()


## Says how many were wrong and ends the program.
func _end() -> void:
	for n: String in ignored:
		_say(_kind(n) in KNOWN, "does nothing in a fight: %s (%d times)%s" % [n, ignored[n], ", known: " + KNOWN[_kind(n)] if _kind(n) in KNOWN else ""])
	print(preload("res://port/verdict.gd").line("over_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Only the commands of a scene that order its fight.
func _order_of(file: int, number: int) -> void:
	var p := field.people
	p.command(6, 0, PackedInt64Array([file]), PortScripts.open([0, 0, 0], 1, 0, 1))
	var r := PortScripts.open(p.words_of(1, number, 1), 1, number, 1)
	var i := 3
	while i < r.words.size():
		var w := int(r.words[i])
		var n := w >> 8 & 255 if w & 255 < 0xf0 else 0
		if w & 255 in [0x16, 0x17, 0x18, 0x0a]:
			p.command(w & 255, w >> 16 & 255, r.words.slice(i + 1, i + 1 + n), r)
		i += 1 + n


## Asks for one topic, then for the way out.
func _topic(file: int, number: int, topic: int, topics: int, next: int) -> void:
	var robot := PortLessonRobot.new()
	robot.topics = [topic] if topic and topic < topics else []
	var heard := {}
	var last := ""
	for i in 20000:
		if not field.fight:
			break
		robot.step(field, i)
		for r in field.fight_scene.scripts.runs:
			if not heard.has(r.number):
				heard[r.number] = i
			last = "%d at %d waits %s" % [r.number, r.pc, r.waits]
		field._physics_process(1.0 / 60)
	if field.fight:
		for f in field.fight.fighters:
			var a := f.actor as PortFighter
			print("    ", [f.id, a.at, a.to, a.route, a.hurt, a.held, a.shown, field.fight.scripted.has(f), a.moves.now, a.motion_speed, a._rest, a._drift, a.striking, a.plan])
		print("    people ", field.fight_scene.ones.values().map(func(o: PortPeople.One) -> Array: return [o.id & 0xffff, o.id >> 16, o.actor != null, o.leaves]))
		print("    still ", field.fight.still, " ", field.fight_scene._minds.values())
	if not field.fight:                                  # a topic that needs practice has scripts of its own; without them the robot has only left
		_say(topic == 0 or topic >= topics - 1 or heard.size() > 1, "    topic %d was gone through" % topic)
	_say(not field.fight, "    topic %d: scripts %s, %s" % [topic, heard, "over" if not field.fight else "STAYS: " + last])
	if field.fight:
		return
	var n := _until(func() -> bool: return field.people.scripts.running(1, next) != null, 300)
	_say(n >= 0 and field.people.scene == file, "    then %d.%d" % [file, next])
