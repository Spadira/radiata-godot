extends SceneTree
## What the lessons show and let hear besides their words:  -s port/lesson_shows_check.gd            (no pictures; about 40 s)
## The bars of HP are there only while Jack practises (command 1b of the lesson scripts), and a button the teacher has shut makes the noise for no.

const LESSONS := [[500, 7, 3], [506, 14, 1], [513, 8, 1]]      # file, script that orders the fight, topic to ask for
const LONGEST := 20000             # rounds one lesson may take
const OPENING := 4                 # place of the set with that movement
const SHUT := 0x80000000           # a refusal is heard

var field: PortField               # the game that runs
var wrong := 0                     # how many tests failed


## Counts the noise for no.
class Ear extends PortSound:
	var counted := 0               # how often it was asked for

	## Nothing is heard here.
	func noise(set_of: int, n: int, _loud: float, _mark: int, _place := Callable(), _side := 64, _pitch := 0, _rises := 0.0, _who := 0) -> bool:
		counted += int(set_of == 0 and n == PortPage.REFUSE)
		return true


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## A new game, without figures and moved by hand, with the fight of a lesson ordered.
func _new(file: int, number: int) -> void:
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.hand_out()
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


## Which bars are there: 1 the one of Jack, 2 those of the others.
func _bars() -> int:
	var out := 0
	for b in field.fight_show._bars:
		out |= 2 if b.usual.has("row") else 1
	return out


## Is somebody free to act in this round, as far as the lesson goes?
func _practises() -> bool:
	return field.fight != null and field.fight_scene != null and field.fight.forbidden != 0xffff and not field.people.message.up


## A lesson to its end: bars while he talks and while Jack practises; at the first practice every shut button is tried.
func _lesson(file: int, number: int, topic: int) -> void:
	_new(file, number)
	var robot := PortLessonRobot.new()
	robot.topics = [topic]
	var talks := {}                                      # which bars were there while the choice of topics was up -> rounds
	var works := {}
	var tried := false
	var opening := false                                 # Jack has had the movement his script loads for the beginning
	for i in LONGEST:
		if i > 100 and not field.fight:
			break
		robot.step(field, i)
		field._physics_process(1.0 / 60)
		if not field.fight_scene or not field.fight:
			continue
		opening = opening or (field.fight.led.actor as PortFighter).moves.now / PortMoves.SET == OPENING
		var main: bool = field.fight_scene.scripts.runs.all(func(r: PortScripts.Run) -> bool: return r.number <= 1)
		if main and field.people.message.up:
			talks[_bars()] = talks.get(_bars(), 0) + 1
		elif _practises():
			works[_bars()] = works.get(_bars(), 0) + 1
			if not tried and works.values().max() > 60 and field.fight.forbidden & SHUT and (field.fight.led.actor as PortFighter).state() == 1:
				tried = true
				_try_shut(file)
	_say(field.fight == null, "%d: the lesson is over" % file)
	_say(talks.keys() == [0], "%d: no bars while topics are chosen: %s" % [file, talks])
	_say(works.keys().any(func(n: int) -> bool: return n & 1), "%d: Jack's bar is there in the practice: %s (1 Jack, 2 the others)" % [file, works])
	_say(opening, "%d: Jack stands there as the script of the beginning wants it" % file)
	_say(tried, "%d: a shut button could be tried" % file)
	field.free()


## Presses volty blow, triangle and L1, and asks whether they are heard as the bits say.
func _try_shut(file: int) -> void:
	var ear := Ear.new()
	var was := field.fight_show._sound
	field.fight_show._sound = ear
	var no := field.fight.forbidden
	field.hand_guards = false
	field.fight.strike = false
	field.hand_volty = true
	for i in 10:
		field._physics_process(1.0 / 60)
	field.hand_volty = false
	for i in 10:
		field._physics_process(1.0 / 60)
	_say(ear.counted == int(no & 2 != 0), "%d: volty blow with %x forbidden: heard %d times" % [file, no, ear.counted])
	field.fight.forbidden = no & ~SHUT | 2
	ear.counted = 0
	field.hand_volty = true
	for i in 10:
		field._physics_process(1.0 / 60)
	field.hand_volty = false
	field._physics_process(1.0 / 60)
	_say(ear.counted == 0, "%d: the same without the bit: silent" % file)
	field.fight.forbidden = no
	field.fight_show._sound = was
	ear.free()


## The rule itself, button by button.
func _rules() -> void:
	var of := PortRefusals.of_round
	_say(of.call(1, false, true, SHUT | 1) and not of.call(1, false, true, 1), "attack: heard only with the bit")
	_say(not of.call(1, true, true, SHUT | 1), "who guards does not strike: silent")
	_say(of.call(0x10, true, true, SHUT | 0x10) and of.call(0x30, true, true, SHUT | 0x20), "guard and dodge")
	_say(not of.call(1 | 2, false, true, SHUT | 1), "one action in a round: the volty blow comes first and is allowed")
	_say(of.call(0x80, false, true, SHUT | 0x80) and not of.call(0x80, false, false, SHUT | 0x80), "holding: only with a target")


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	await process_frame
	_rules()
	for x: Array in LESSONS:
		_lesson(x[0], x[1], x[2])
	print("lesson_shows_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
