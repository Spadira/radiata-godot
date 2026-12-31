extends SceneTree
## Jarvis' lesson about ailments, 500.7, played to its end against the course of its script (file 187 part 6, script 10):  -s port/ill_lesson_check.gd [-- FOLDER]
## Once by a player who works stick and buttons when he is bound, as he is told, and once by one who does nothing. Also asked: what the lesson begins with, effects 9013 and e080 (hex).
## With FOLDER and a window, pictures of each ailment, of the camera's own view and of Jack in the ropes.

const TOPIC := 5                   # line of the question
const SCRIPT := 10                 # the one of that topic
const GANZ := 2
const ILLS := [5, 2, 4, 6, 1, 9, 8, 3, 7]      # what he shows, in this order
const EYE := Vector3(74, -445, 576)            # where the camera stands meanwhile, and what it looks at
const TARGET := Vector3(-224, -103, -46)
const FLIES := 120                 # rounds it takes to get there
const GIVEN := 840                 # rounds Jack has to free himself
const TOO_LATE := 13               # what Ganz says then
const FREE := 14                   # and what he says to who is free
const LONGEST := 12000             # rounds

var field: PortField               # the game that runs
var wrong := 0                     # how many tests failed
var _folder := ""                  # for pictures


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## A new game with the fight of the lesson ordered as 500.7 does. Jack is poisoned when it begins.
func _new() -> void:
	if field:
		field.free()
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	if not _folder:
		field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(_folder != "")
	field.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.hand_out()
	PortRecords.of(field.state, field.data, 1)["ailment"] = PortEffects.POISONED
	var p := field.people
	p.command(6, 0, PackedInt64Array([500]), PortScripts.open([0, 0, 0], 1, 0, 1))
	var r := PortScripts.open(p.words_of(1, 7, 1), 1, 7, 1)
	var i := 3
	while i < r.words.size():
		var w := int(r.words[i])
		var n := w >> 8 & 255 if w & 255 < 0xf0 else 0
		if w & 255 in [0x16, 0x17, 0x18, 0x0a]:
			p.command(w & 255, w >> 16 & 255, r.words.slice(i + 1, i + 1 + n), r)
		i += 1 + n


## The game as it looks now.
func _picture(called: String) -> void:
	if not _folder:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_folder.path_join(called + ".png"))


## The lesson from the first word to the last. works: the player struggles when he is bound.
func _lesson(works: bool) -> void:
	var name_of := "struggles" if works else "does nothing"
	_new()
	var robot := PortLessonRobot.new()
	robot.topics = [TOPIC]
	var pages: Dictionary = {}                           # first line of each speech of the script -> its number
	var shown: Array = []                                # what Ganz has had, in order
	var between := true                                  # he was well before each of them
	var ill := {}                                        # rounds each has lasted
	var last := 0
	var spoken: Array = []                               # numbers of the speeches in order
	var began := -1                                      # round in which the camera was taken, reached its place, and was given back
	var there := -1
	var back := -1
	var bound := -1                                      # the same for Jack in the ropes
	var may := -1                                        # from when on he may struggle
	var freed := -1
	var first := true
	for i in LONGEST:
		if i > 100 and not field.fight:
			break
		robot.step(field, i)
		var fight := field.fight
		if fight and may >= 0 and freed < 0 and works and i % 6 == 0:
			fight.strike = true
		field._physics_process(1.0 / 60)
		if _folder and i % 4 == 0:
			await process_frame
		fight = field.fight
		var beside := field.fight_scene
		if not fight or not beside:
			continue
		var jack := fight.led.actor as PortFighter
		if first and not fight.forbidden == 0xffff or first and beside.scripts.running(1, SCRIPT):
			first = false
			_say(jack.effects.ailment == 0 and jack.effects.has(128), "%s: poison is healed when the lesson begins, and his small blows make Ganz flinch" % name_of)
		if not beside.scripts.running(1, SCRIPT):
			continue
		if not pages:
			var texts: Dictionary = beside._of_scene[str(SCRIPT)]["text"]
			for n: String in texts:
				pages[texts[n][1][0]["text"]] = int(n)
		var m := field.people.message
		if m.up and pages.has(m._pages[0]["text"]) and (not spoken or spoken[-1] != pages[m._pages[0]["text"]]):
			spoken.append(pages[m._pages[0]["text"]])
		var ganz := beside.fighter(GANZ).actor as PortFighter
		var now := ganz.effects.ailment
		if now and now != last:
			between = between and last == 0
			shown.append(now)
		if now:
			ill[now] = ill.get(now, 0) + 1
			if ill[now] == 14:
				await _picture("ganz_%d_early" % now)
			if ill[now] == 55:
				await _picture("ganz_%d" % now)
		last = now
		if fight.held_by and began < 0:
			began = i
		if began >= 0 and there < 0 and fight.eye.distance_to(EYE) < 1 and fight.target.distance_to(TARGET) < 1:
			there = i
		if there >= 0 and back < 0:
			if not fight.held_by:
				back = i
				_say(shown.size() == ILLS.size(), "%s: the camera stays until all have been shown" % name_of)
			elif fight.eye.distance_to(EYE) > 1:
				_say(false, "%s: the camera leaves its place" % name_of)
				there = -1
				break
		if jack.effects.ailment == PortEffects.BOUND:
			if bound < 0:
				bound = i
			if may < 0 and not fight.forbidden & PortFight.NO_SHAKING:
				may = i
			if i == bound + 14:
				await _picture("jack_ropes" + ("" if works else "_2"))
			if i == bound + 60:
				_say(jack.paint and not jack.fading(), "%s: Jack has taken on the colour of the ropes" % name_of)
				await _picture("jack_bound" + ("" if works else "_2"))
		elif bound >= 0 and freed < 0:
			freed = i
			await _picture("jack_free" if works else "jack_healed")
		elif freed >= 0 and i == freed + 30:
			await _picture("jack_free_later" if works else "jack_healed_later")
	_say(shown == ILLS and between, "%s: Ganz shows %s, one after the other, and is well between them" % [name_of, shown])
	_say(ill.values().all(func(n: int) -> bool: return n >= 60), "%s: each for a while, rounds: %s" % [name_of, ill])
	_say(there - began in range(FLIES - 6, FLIES + 2), "%s: the camera is at its own place %d rounds after it was taken" % [name_of, there - began])
	_say(back > there and bound > back, "%s: it is back behind Jack before he is bound" % name_of)
	_say(bound >= 0 and may > bound, "%s: Jack is bound, and may struggle %d rounds later, after the speech" % [name_of, may - bound])
	if works:
		_say(freed > may and freed - may < GIVEN, "%s: he is free %d rounds later" % [name_of, freed - may])
	else:
		_say(freed - may in range(GIVEN - 2, GIVEN + 4), "%s: Ganz heals him %d rounds later" % [name_of, freed - may])
	var told := range(13) + [FREE if works else TOO_LATE, 15]
	_say(spoken == told, "%s: what is said: %s" % [name_of, spoken])
	_say(not field.fight, "%s: the lesson ends" % name_of)


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	_folder = args[0] if args else ""
	PortField.silent = true
	await _lesson(true)
	await _lesson(false)
	print("ill_lesson_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
