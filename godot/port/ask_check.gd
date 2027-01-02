extends SceneTree
## Where the hand begins and stops in a question of window 9, and in the choice of a talk after it:  godot --headless -s port/ask_check.gd

const SECOND := 0x01020401  # window 9: colour 1, sign 4, answers without a way out, begins at the second answer
var wrong := 0  # how many tests failed
var given := []  # answers in the order they came


## All tests in one go, without pictures.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = PortJack.new()
	people.open(data, null, PortState.new())
	var m := people.message
	m.look(data, Mods.new(data.path_join("../mods"), false))
	m.answered.connect(func(which: int) -> void: given.append(which))
	var text := {"1": [[], [_page("Go up?")]], "2": [[], [_page("Yes\nNo\nLater")]]}  # question and answers as a room has them
	people._ask(text, 1, SECOND)
	_tell("window 9 begins at", m._choice, 2)
	_tell("its sign", m._look.sign_of if m._look else 4, 4)
	_cross(m)
	_talk(m, "a talk after it")
	people._ask(text, 1, SECOND)
	m.close()                                            # the room is left before an answer
	_talk(m, "a talk after a window that was closed")
	people._ask(text, 7, SECOND)                       # no such line: nothing comes up
	_talk(m, "a talk after a window without text")
	_ends(people, text)
	_noises(people, text)
	_pen(people, text)
	var r := PortScripts.Run.new()
	var timed := _page("One\nTwo", 2).merged({choice_limit = 3})
	m.start(1, [[], [timed]], func(_n: int) -> String: return "", 1)
	m.step(false)
	_tell("choice clock during opening", people.scripts.holds(5, 1, 1, r), true)
	m.step(false)
	m.step(true)
	_tell("timeout while buttons are blocked", [m.up, m.answer], [false, 0])
	m.start(1, [[], [_page("One\nTwo", 2)]], func(_n: int) -> String: return "", 1)
	for i in 18:
		m.step(false)
	m.step(false, 1)
	_tell("live choice is zero based", people.scripts.holds(5, 0, 1, r), true)
	m.step(true)
	_tell("finished choice is one based", people.scripts.holds(5, 0, 2, r), true)
	var positioned := _page("One\nTwo", 2).merged({choice_at = true, leave = true, choice_limit = 0xffff})
	m.start(1, [[], [positioned]], func(_n: int) -> String: return "", 1)
	m.step(false, 1, true)
	_tell("positioned choice accepts movement immediately and ignores cancel", [m.up, m.choice_answer()], [true, 1])
	m.step(true)
	_tell("positioned choice confirms", [m.up, m.answer], [false, 2])
	var plain := PortMessage.new()
	plain.start(1, [[], [timed]], func(_n: int) -> String: return "", 1)
	for i in 3:
		plain.step(false)
	_tell("choice timeout with plain text", plain.up, false)
	plain.free()
	print("ask_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Three answers, five steps down and five up: in window 9 the hand stops at the ends, in a talk it goes round.
func _ends(people: PortPeople, text: Dictionary) -> void:
	var m := people.message
	people._ask(text, 1, SECOND)
	_tell("window 9, down: hand", _walk(m, 1), [3, 3, 3, 3, 3])
	if m._look:
		_tell("  a dark streak behind the pen", m._look.flat.streak.pieces().size() > 0, true)
	_tell("  up", _walk(m, -1), [2, 1, 1, 1, 1])
	people._ask({"2": text["2"]}, 1, SECOND)             # answers without a question
	_tell("  without a question, down", _walk(m, 1), [3, 3, 3, 3, 3])
	m.start(1, [[1], [_page("Which?\nOne\nTwo\nThree", 3)]], func(_n: int) -> String: return "Jack", 1)
	_tell("a talk, down: hand", _walk(m, 1), [2, 3, 1, 2, 3])
	_tell("  up", _walk(m, -1), [2, 1, 3, 2, 1])
	m.close()


## The paper comes with the noise of its order: the number above the set, set ffff = none; without text there is none.
func _noises(people: PortPeople, text: Dictionary) -> void:
	people.sound.open(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", false))
	people.sound.noting = true
	people._ask(text, 1, SECOND, 0x90000)
	_tell("its noise", people.sound.notes.map(func(n: Array) -> Array: return [n[0], n[1], int(n[2])]), [["0", 9, PortPage.LOUD]])
	people.sound.notes.clear()
	people._ask(text, 1, SECOND, 0xffff)
	people._ask(text, 7, SECOND, 0x90000)
	_tell("without one, without text", people.sound.notes, [])
	var sounding := people.sound.voices.size()
	people._ask(text, 1, SECOND, 0x02170041)             # an order of room 3df: a set there is none of
	_tell("an unknown set: nothing sounds", [people.message.up, people.sound.voices.size() - sounding, people.sound.notes.any(func(n: Array) -> bool: return n[3] == "")], [true, 0, false])
	people.message.close()


## The pen is hidden while the paper slides in, and the question listens once it stands; not while the pen moves, and the answer comes when the paper is gone.
func _pen(people: PortPeople, text: Dictionary) -> void:
	var m := people.message
	if not m._look:
		return
	people._ask(text, 1, SECOND)
	var hidden := []
	for i in 21:
		m.step(false)
		hidden.append(m._look._pen.part(1).bits & PortFlat.HIDDEN != 0 and m._look._pen.part(2).bits & PortFlat.HIDDEN != 0)
	_tell("rounds without a pen, then it is there", [hidden.count(true), hidden[-1]], [19, false])
	m.close()
	people._ask(text, 1, SECOND)
	for i in 20:
		m.step(true, 1)
	_tell("deaf for 20 rounds", [m.up, m._choice], [true, 2])
	m.step(false, 1)
	_tell("in the next one the hand moves", m._choice, 3)
	given.clear()
	for i in 6:
		m.step(true)
	_tell("no button counts while the pen moves", m._slides_out, 0)
	m.step(true)
	for i in 21:
		m.step(false)
	_tell("the paper still leaves", [given, m.up], [[], true])
	m.step(false)
	_tell("it is gone: the answer", [given, m.up], [[3], false])
	m.start(1, [[], [_page("One\nTwo", 2).merged({leave = true})]], Callable(), 0)
	_listen(m)
	m.step(true, 0, true)
	_tell("a talk, cross and circle at once: circle", given, [3, 0])


## Where the hand is after each of five steps; way: 1 down, -1 up. Waits until the question listens.
func _walk(m: PortMessage, way: int) -> Array:
	_listen(m)
	return range(5).map(func(_i: int) -> int:
		m.step(false, way)
		_listen(m)
		return m._choice)


## Until it listens.
func _listen(m: PortMessage) -> void:
	while m._deaf > 0:
		m.step(false)


## A page that waits for a button; choices: how many of its last lines can be chosen.
func _page(text: String, choices := 0) -> Dictionary:
	return {who = 0, text = text, wait = -1, key = true, choices = choices}


## One line of the result: what is, and what it should be. Counts the wrong ones.
func _tell(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		wrong += 1
	print("%s  %s: %s%s" % ["right" if got == want else "WRONG", what, got, "" if got == want else ", should be %s" % [want]])


## Waits until the question listens, then presses cross once.
func _cross(m: PortMessage) -> void:
	_listen(m)
	m.step(true)


## A choice inside a talk: begins at the first answer, without sign, and a quick cross takes that one.
func _talk(m: PortMessage, when: String) -> void:
	m.start(1, [[1], [_page("Will you?\nYes\nNo", 2)]], func(_n: int) -> String: return "Jack", 1)
	_tell(when + " begins at", m._choice, 1)
	_tell("  its sign", m._look.sign_of if m._look else 0, 0)
	_cross(m)
	_tell("  a quick cross gives", given[-1] if given else 0, 1)
