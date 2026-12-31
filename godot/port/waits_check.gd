extends SceneTree
## Do scripts wait for the right thing, and what comes with a message?  godot --headless -s port/waits_check.gd
## Marks inside a text, black bars of a message, the cross-fade, the music, the shaking pad, silent steps (Wait_GoesOn, Cmd89_Message, Cmd31_FigureValues).

const TALK := "One two three four five six."

var _wrong := 0
var _field: PortField              # the game that runs
var _people: PortPeople            # its people


## Notes only what it was told about the shoes.
class Listener extends PortSteps:
	var shoes_were: Array = []

	## Instead of a step.
	func step(_who: int, _w: PortJack, _now: Array[Transform3D], _ground: PortGround, shoes: Array) -> void:
		shoes_were = shoes


## One comparison.
func _say(ok: bool, what: String) -> void:
	print("%s %s" % ["right" if ok else "WRONG", what])
	_wrong += int(not ok)


## So many rounds.
func _rounds(many: int) -> void:
	for i in many:
		_field._physics_process(1 / 60.0)


## A script that waits for this and ends. word: kind of the wait, its detail in the upper half.
func _wait(word: int) -> PortScripts.Run:
	var r := PortScripts.open([0, 0, 0, 0x103, word, 0], 3, 999, 1)
	_people.scripts.runs.append(r)
	_people.scripts.run(r)
	return r


## How many rounds until this is so, `most` = never.
func _until(so: Callable, most := 400) -> int:
	for i in most:
		if so.call():
			return i
		_rounds(1)
	return most


## The room says line n; bits as in command 89.
func _says(bits: int, n := 1) -> void:
	_people.command(0x89, bits, PackedInt64Array([n]), PortScripts.open([0, 0, 0], 3, 999, 1))


## Everything as at the beginning.
func _quiet() -> void:
	_people.message.close()
	_rounds(20)


## All of it.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	Room.bare = true
	PortField.silent = true
	_field = PortField.new()
	root.add_child(_field)
	_people = _field.people
	_people.show_figures = false
	_field.set_physics_process(false)
	_field.fights = true
	_field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_field.hand_out()
	_rounds(60)
	_people._rooms_read["text a3"] = {"1": [[], [{who = 0, text = TALK, wait = -1, key = true}]], "2": [[], [{who = 0, text = TALK, wait = -1, key = true}, {who = 0, text = TALK, wait = -1, key = true}]],
			"3": [[], [{who = 0, text = "Well?\nYes\nNo", wait = -1, key = true, choices = 2}]]}
	_marks()
	_bars()
	_fades()
	_music()
	_pad()
	_soles()
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## Wait 4 with a number: until the writing has passed the mark, also when a press shows the whole page or the page is left.
func _marks() -> void:
	_people._text_marks = {"ra3": {"1": [[0, 0, 4, 1], [0, 0, 14, 2]], "2": [[0, 0, 14, 5], [1, 0, 4, 6]]}}
	_says(6)
	var first := _wait(4 | 1 << 16)
	var second := _wait(4 | 2 << 16)
	var none := _wait(4 | 3 << 16)
	var m := _people.message
	_say(first.pc > 0, "the mark is not there with the first letter")
	_until(func() -> bool: return first.pc == 0)
	_say(m._shown in [4, 5, 6] and second.pc > 0, "mark 1 behind 4 letters: over at %d" % m._shown)
	_until(func() -> bool: return second.pc == 0)
	_say(m._shown in [14, 15, 16], "mark 2 behind 14 letters: over at %d" % m._shown)
	_rounds(120)
	_say(m.up and none.pc > 0, "a mark that never comes: the wait lasts while the text stands")
	m.close()
	_rounds(2)
	_say(none.pc == 0, "and is over with it")
	_says(6, 2)
	_say(m.mark == 0, "each text begins at 0")
	var hurried := _wait(4 | 5 << 16)
	var later := _wait(4 | 6 << 16)
	_rounds(2)
	m.step(true)
	_until(func() -> bool: return hurried.pc == 0, 60)
	_say(hurried.pc == 0 and later.pc > 0, "a page that is hurried passes its mark, not that of the next page")
	_until(func() -> bool: return not m.writing(), 60)
	m.step(true)
	m.step(true)
	_until(func() -> bool: return later.pc == 0, 60)
	_say(later.pc == 0, "the mark of the second page as well")
	_quiet()
	_people._text_firm = {"ra3": {"1": [[0, 0, 6, 1], [0, 0, 12, 0]]}}      # text command 15.3: between these two the button does not hurry it
	_says(6)
	_rounds(2)
	m.step(true)
	m.step(false)
	_say(m._shown in [6, 7], "a hurry ends where the text holds against it, not at %d" % m._shown)
	m.step(true)
	_say(m._shown < 9, "a press there does nothing, not up to %d" % m._shown)
	_until(func() -> bool: return m._shown > 12)
	var at := m._shown
	m.step(true)
	_say(m._shown >= mini(at + 3, m._stop_at()), "behind it the button hurries again")
	_people._text_firm = {}
	m.close()
	_quiet()


## Bars that come with a message and go with it: also when another message, a room, a page or a fight takes its place. They hold nobody up.
func _bars() -> void:
	_people._text_marks = {}
	var m := _people.message
	_says(0xc6)
	_rounds(8)
	_say(_people.bars == 1, "bit 6: the bars are there after 8 rounds")
	m.close()
	_rounds(1)
	var free := _field.may_open_menu()
	_rounds(7)
	_say(_people.bars == 0 and free, "bit 7: gone 8 rounds after its end, and Jack is free from the first")
	_says(6)
	_rounds(8)
	_say(_people.bars == 0, "without the bits none come")
	_says(0x46)
	_rounds(8)
	m.close()
	_rounds(20)
	_say(_people.bars == 1, "without bit 7 they stay")
	_says(0x86)
	_says(6)
	_rounds(10)
	_say(_people.bars == 0 and m.up, "another message closes the one before: the bars go")
	_says(0xc6, 9)
	_rounds(10)
	_say(_people.bars == 0, "no such line, no bars")
	_says(0xc6, 3)
	_until(func() -> bool: return m._deaf <= 0)
	_rounds(10)
	_say(_people.bars == 1 and m._choices() == 2, "a question has them too")
	m.step(true)
	_rounds(8)
	_say(_people.bars == 0 and not m.up, "they go with its answer")
	_says(0xc6)
	_rounds(10)
	_field.enter("14", 1)
	_rounds(8)
	_say(_people.bars == 0, "another room: gone")
	_field.enter("a3", 1)
	_rounds(20)
	_people._rooms_read["text a3"] = _people._rooms_read.get("text a3", {})
	_says(0xc6)
	_rounds(10)
	m.close()
	_field.page = PortPage.new()
	_rounds(8)
	_say(_people.bars == 0, "a page, as that of a shop, opens at once: gone behind it")
	_field.page.free()
	_field.page = null
	_says(0xc6)
	_rounds(10)
	_people.days.fight = {room = 0, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	_people.days.fighting = true
	_rounds(3)
	_say(_field.fight == null and _people.bars > 0 and _people.bars < 1, "a fight is ordered in the middle of it: it waits while they go out (Fight_Enter, step 2)")
	_rounds(7)
	_say(_field.fight != null and _people.bars == 0, "and begins when they are gone")
	if _field.fight:
		_field._leave_fight()
		_people.days.fighting = false
		_rounds(1)
		_say(_people.bars == 0, "and not back after it")
	_quiet()


## Wait 3: with 1 only until the old picture is caught, which it is at once; without it as long as the dark moves.
func _fades() -> void:
	_people.show.command(0x67, 0, PackedInt64Array([60, 0]))
	var caught := _wait(3 | 1 << 16)
	_rounds(1)
	_say(_people.show.cross > 0 and caught.pc == 0, "a cross-fade of 60 rounds: what waits for the old picture goes on at once")
	_rounds(80)
	_people.fade(1, 30)
	_rounds(1)
	var dark := _wait(3)
	_say(dark.pc > 0, "while it gets dark the wait lasts")
	_people.fade(0, 0)
	_rounds(3)
	_say(dark.pc == 0, "and no longer")


## Wait 13: until the change of music is done, with 0 until no piece plays. It ends also where no sound is.
func _music() -> void:
	var s := _people.sound
	_people.scripts.runs.clear()                         # the room's own script orders its music again and again
	s.begin_anew()
	s.music(0, 1, 20000, 0, 0)
	s.back_to(0)
	_rounds(4)
	var none := _wait(13 | 1 << 16)
	_rounds(1)
	_say(none.pc == 0 and s.playing == 0, "a piece plays and nothing changes: goes on")
	s.clear(0, 60)
	_rounds(1)
	var change := _wait(13 | 1 << 16)
	var still := _wait(13)
	var took := _until(func() -> bool: return change.pc == 0)
	_say(took >= 58 and took <= 66, "the music goes within 60 rounds: held for %d" % took)
	_rounds(1)
	_say(still.pc == 0, "silence: the other wait is over too")
	var files := s._files
	s._files = {}
	s.music(0, 1, 20000, 0, 0)
	s.back_to(0)
	_rounds(1)
	var mute := _wait(13)
	_say(_until(func() -> bool: return mute.pc == 0) < 10, "without any sound there it ends as well")
	s._files = files


## Wait 8: as long as the pad shakes by a script's order, with and without a pad.
func _pad() -> void:
	var r := PortScripts.open([0, 0, 0, 0x80000183, 20 << 16 | 200, 0x103, 8, 0], 3, 998, 1)
	_people.scripts.runs.append(r)
	_people.scripts.run(r)
	var took := _until(func() -> bool: return r.pc == 0)
	_say(took >= 19 and took <= 21, "the pad shakes for 20 rounds: held for %d" % took)
	r = PortScripts.open([0, 0, 0, 0x80000183, 200 << 16 | 200, 0x80000082, 0x103, 8, 0], 3, 998, 1)
	_people.scripts.runs.append(r)
	_people.scripts.run(r)
	_say(_until(func() -> bool: return r.pc == 0) <= 1, "stopped: over at once")


## Command 31 with 800 (hexadecimal) makes somebody's steps silent, with 400 heard again.
func _soles() -> void:
	var ear := Listener.new()
	var was := _people.steps
	_people.steps = ear
	var told := []
	for word: int in [0, 0x800, 0, 0x400]:
		if word:
			_people.command(0x31, 0, PackedInt64Array([word]), PortScripts.open([0, 0, 0], 3, 999, 1))
		_people.feet(1, _field.jack)
		told.append(ear.shoes_were[2] if ear.shoes_were else -1)
	_people.steps = was
	_say(told.map(func(n: float) -> int: return int(n)) == [0, 1, 1, 0], "steps silent: %s" % [told])
