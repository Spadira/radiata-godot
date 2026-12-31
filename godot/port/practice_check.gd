extends SceneTree
## The book of lessons (scene 800.3): for each kind of weapon all 20, chosen on the page and won one after the other, up to what is said and noted for all of them (800.7). First a lost
## one and one that was not chosen: nothing goes on then. The fights are won by the button of the tests, not fought: what their rules ask for is not looked at here.
##   godot --headless -s port/practice_check.gd -- [KIND ..]      only these kinds of weapon, 1 to 4
##   ... -- fought [KIND ..]       the first lessons of each kind are really fought, by a Jack of level 20 with a weapon of middling strength and a long combo, by pressing circle
##                                 all the time, until one is lost; the first has to be won
## With PIC=beginning of a file name and a window: pictures of the time left.

const BOOK := [800, 3]             # the scene
const ROOM := "1fc"
const FLAGS := 0x44c               # two flags for each lesson, 50 lessons for each kind
const ALL := 0x340                 # flag: all of the first kind are done
const LESSON := 29                 # variables
const LEFT := 30
const LOCK := 0x212                # flag: what he wears stays
const LONG := 6000                 # rounds a step may take
const LATE := 1000000.0            # a time behind every limit
const LEVEL := 20                  # of the Jack who really fights
const PRACTISED := 200             # fights he has had with the weapon

var wrong := 0                     # tests that failed
var _cases := 0                    # and how many were tried
var field: PortField
var data := ""


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var good := str(here) == str(there)
	_cases += 1
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, here, "" if good else ", should be %s" % [there]])


## All kinds that are asked for.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	if not OS.has_environment("PIC"):
		Engine.physics_ticks_per_second = 960                # nothing here is for the eye
		Engine.max_physics_steps_per_frame = 16
	else:
		Engine.max_physics_steps_per_frame = 1               # no round passes without its picture
	await process_frame
	var asked := OS.get_cmdline_user_args()
	var fought := asked.has("fought")
	for kind in 4:
		if asked.size() == int(fought) or str(kind + 1) in asked:
			await _kind(kind + 1, fought)
	print(preload("res://port/verdict.gd").line("practice_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Waits until this is so. false = it did not come.
func _until(what: Callable, presses := false) -> bool:
	for i in LONG:
		if what.call():
			return true
		if presses and i % 20 == 0 and field.fight and field.showing:
			field.press_talk()
		await physics_frame
	return false


## How far lesson n (from 0) of this kind is: 0 hidden, 1 to be shown, 2 open, 3 done.
func _reached(kind: int, n: int) -> int:
	return field.state.flag(FLAGS + 2 * (50 * (kind - 1) + n), 1)


## Opens the book and takes line n; below 0 = leaves it. true = the fight has begun, or for "leaves it" the scene is over.
func _choose(n: int) -> bool:
	field.people.play_scene(BOOK[0], BOOK[1], false)
	if not await _until(func() -> bool: return field.page is PortLessonsPage):
		return false
	if n < 0:
		field.page.close(1)
		return await _until(func() -> bool: return not field.page and not field.people.scripts.running(1, BOOK[1]))
	field.page._chosen(n)
	return await _until(func() -> bool: return field.fight and not field.showing and not is_instance_valid(field.zoom) and field.fight.end.time > 5)


## From the result back to the field, and until what is said there is over.
func _home() -> bool:
	return await _until(func() -> bool: return not field.fight and not field.people.days.fighting and not field.people.scripts.running(1, 7) and not field.state.flags[0], true)


## Makes him somebody who comes to the lessons after a while: level, practice, and a combo of as many cheap attacks as the weapon carries.
func _grow(kind: int) -> void:
	var s := field.state
	var record := PortRecords.of(s, data, 1)
	PortRecords.give(s, data, 1, PortRecords.needs(data, int(record["curve"]), LEVEL) - int(record["experience"]))
	record["hp"] = PortRecords.most_hp(record)
	s.vars[PortCombo.PRACTICE + kind - 1] = PRACTISED
	var weapon := PortCombo.weapon(s, data)
	var row := []
	var all := range(PortCombo.ATTACKS)
	all.sort_custom(func(a: int, b: int) -> bool: return PortCombo.cost(data, kind, a) < PortCombo.cost(data, kind, b))
	while row.size() < PortCombo.MOST:
		var next := all.filter(func(a: int) -> bool: return PortCombo.fits(s, data, weapon, row, a))
		if not next:
			break
		row.append(next[0])
	PortCombo.store(s, kind, row)
	print("       level %d, strength of the weapon %s, it carries %d, combo %s" % [record["level"], weapon["weapon"]["strength"], PortCombo.room(weapon), row])


## Strikes until the lesson is decided. The result: 1 won, 2 lost, 0 neither within LONG rounds.
func _fight(kind: int, n: int) -> int:
	var most := 0                      # hits in a row
	var end := field.fight.end
	for i in LONG:
		if field.showing or not field.fight:
			break
		if i % 12 == 0:
			field.fight.strike = true
		var me := field.fight.led.actor as PortFighter
		most = maxi(most, me.notes.most if me.notes else 0)
		await physics_frame
	var got := field._result >> 8 & 0x7f if field.showing else 0
	print("       kind %d, lesson %d fought: %s after %.1f s, rules %s, most hits in a row %d" % [kind, n + 1, ["not decided", "won", "lost"][got] if got < 3 else str(got), end.time / 60.0, end.rules, most])
	return got


## One kind of weapon from a new game on. fought: only the first lessons, and no help.
func _kind(kind: int, fought := false) -> void:
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_meta("pages", true)
	field.start(data, Mods.new("", true), ROOM, 1)
	field.state.clock = int(12.0 * 216000)
	field.hand_out()
	var things: Dictionary = PortKnown.json(data.path_join("battle/things.json"))
	var fit := things.keys().filter(func(n: String) -> bool: return int(things[n]["weapon"]["sort"]) == kind and int(things[n]["weapon"]["strength"]) > 0)
	if fought:
		fit.sort_custom(func(a: String, b: String) -> bool: return int(things[a]["weapon"]["strength"]) < int(things[b]["weapon"]["strength"]))
		fit = fit.slice(fit.size() / 2)
	for n: String in fit:                                    # the first of them he may wear
		field.state.things.get_or_add(1, {})[int(n)] = 1
		field.people.days.wear(1, 2, int(n) | 1 << 16)
		if PortCombo.sort_of(PortCombo.weapon(field.state, data)) == kind:
			break
	if fought:
		_grow(kind)
	for i in 60:
		await physics_frame
	tell("kind %d: he leaves the book" % kind, [await _choose(-1), field.fight != null, field.state.vars[LESSON], _reached(kind, 0), _reached(kind, 1)], [true, false, 0, 2, 0])
	if not await _choose(0):
		tell("kind %d: the first lesson begins" % kind, false, true)
		return
	tell("    which lesson, what he wears is locked", [field.state.vars[LESSON], field.state.flags[LOCK]], [1, 1])
	var clock: Variant = field.get("clock_shown")
	tell("    the time left is shown, and where its hand stands", [clock != null, absf(0x1734 - field.state.vars[LEFT] - clock._mark._moves.time) < 1.5 if clock else 0], [true, true])
	if OS.has_environment("PIC"):
		await _pictures(kind)
	field.fight.end.time = LATE
	await _until(func() -> bool: return field.showing != null or not field.fight)
	tell("    lost: result, lesson, lock, how far", [field._result >> 8 & 0x7f, field.state.vars[LESSON], field.state.flags[LOCK], _reached(kind, 0), _reached(kind, 1)], [2, 0, 0, 2, 0])
	await _end(kind, false)
	await _home()
	if fought:
		var n := 0
		while n < 20 and await _choose(n) and await _fight(kind, n) == 1:
			n += 1
			if not await _home():
				break
		tell("    the first lesson is won by striking, and noted", [n > 0, _reached(kind, 0), _reached(kind, 1) > 0], [true, 3, true])
		field.queue_free()
		await process_frame
		return
	var how := []
	for n in 20:
		var began: bool = await _choose(n) if _reached(kind, n) else false
		if not began:
			break
		field.press_talk()
		await _until(func() -> bool: return field.showing != null)
		how.append([_reached(kind, n), _reached(kind, n + 1) if n < 19 else 1])
		if n == 1:
			await _end(kind, true)
		if n == 18:
			tell("    after 19 nothing is said yet", field.state.flags[ALL + kind - 1], 0)
		if not await _home():
			print("       lesson %d does not end" % (n + 1))
			break
	tell("    won, lesson after lesson: done, and the next one is there", [how.size(), how.all(func(x: Array) -> bool: return x == [3, 1])], [20, true])
	tell("    all 20 are noted (800.7)", field.state.flags[ALL + kind - 1], 1)
	tell("    and the other kinds stand where they were", range(1, 5).filter(func(k: int) -> bool: return k != kind and (_reached(k, 0) != 1 or _reached(k, 1))), [])
	field.queue_free()
	await process_frame


## How it ends: which word comes and goes, how the leader stands, that the camera goes round him, and that no music of victory is played.
func _end(kind: int, done: bool) -> void:
	var show: Variant = field.showing
	var word: Variant = show.get("word") if show else null
	var me := field.fight.led.actor as PortFighter
	var eye := field.fight.eye
	var there := word != null
	tell("    the word (2 done, 3 lost), and his movement (5 cheers, 7 mourns)", [int(word._mark._moves.now) % PortMoves.SET if word else 0, me.moves.now % PortMoves.SET], [2, 5] if done else [3, 7])
	var rounds := 0
	var most := 0.0
	var shots := [4, 12, 30, 60, 100, 160, 260, 420, 520]          # rounds of which a picture is taken
	while is_instance_valid(show) and field.showing == show and rounds < ((540 if OS.has_environment("PIC") else 280) if done else 340):
		if OS.has_environment("PIC") and shots and rounds >= shots[0]:
			shots.pop_front()
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s%d_%s_%03d.png" % [OS.get_environment("PIC"), kind, "done" if done else "lost", rounds])
			if not is_instance_valid(show):
				break
		await physics_frame
		rounds = show._rounds if is_instance_valid(show) else LONG
		most = maxf(most, field.fight.eye.distance_to(eye) if field.fight else 0.0)
	tell("    the word has gone, the camera has moved round him", [show != null and is_instance_valid(show) and show.get("word") == null and there, most > 100], [true, true])
	var clock: Variant = field.get("clock_shown")
	if clock and OS.has_environment("PIC") and done:
		tell("    behind the page the clock stays clear, in a view of its own", clock.get("_view") != null, true)
	if clock:
		tell("    the clock has come in to its place, though it was decided early", [clock._mark.at.y, clock._mark._was.y], [0.0, 0.0])


## The clock at the beginning and with little time left.
func _pictures(kind: int) -> void:
	for left: int in [600, 420, 59]:
		field.fight.end.time = field.fight.end.rules[1][1] - left
		for i in 30:
			await physics_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s%d_%d.png" % [OS.get_environment("PIC"), kind, left])
