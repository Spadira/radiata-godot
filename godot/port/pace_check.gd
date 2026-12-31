extends SceneTree
## Are the letters of a text written as fast as in the original, one by one, and who moves the mouth meanwhile?  godot --headless -s port/pace_check.gd
## Rounds counted by hand from Text_Draw, Message_Letter and MessageCmd_Wait; no exported data needed.

var _wrong := 0


## One comparison.
func _say(ok: bool, what: String) -> void:
	print("%s %s" % ["right" if ok else "WRONG", what])
	_wrong += int(not ok)


## A message box with one line of these pages, just opened.
func _said(pages: Array) -> PortMessage:
	var m := PortMessage.new()
	root.add_child(m)
	m.start(1, [[1], pages], func(_n: int) -> String: return "Somebody", 1)
	return m


## A page as the tool writes it.
func _page(text: String, more := {}) -> Dictionary:
	return {who = 1, text = text, wait = -1, key = true}.merged(more, true)


## How many letters stand after each of so many rounds.
func _letters(m: PortMessage, rounds: int) -> Array:
	var seen := []
	for i in rounds:
		m.step(false)
		seen.append(m._shown)
	return seen


## Rounds until the page or the message is another one.
func _lasts(m: PortMessage, most := 2000) -> int:
	var page := m._page
	for i in most:
		m.step(false)
		if not m.up or m._page != page:
			return i + 1
	return -1


## All of it.
func _initialize() -> void:
	await process_frame
	var usual := [_page("abc def\nghi", {wait = 10}), _page("abcdef", {wait = 10})]
	# the first page begins with the eight rounds a letter takes before the line says otherwise: three letters at once
	var got := _letters(_said(usual), 12)
	_say(got == [3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6], "three rounds a letter, a space as long as a letter: %s" % [got])
	var m := _said(usual)
	_lasts(m)
	got = _letters(m, 7)
	_say(got == [1, 1, 2, 2, 2, 3, 3], "a later page begins with one letter: %s" % [got])
	_say(_lasts(_said([_page("abcdefghij", {wait = 10}), _page("x")])) == 34, "the wait begins when the last letter has had its time")
	_say(_letters(_said([_page("abcdef", {pace = [[0, 0]]})]), 1) == [6], "time 0: the whole page at once")
	got = _letters(_said([_page("abcdefgh", {pace = [[0, 0x300], [4, 0x700]]})]), 20)
	# the first slower letter comes when the old time has gone by but takes the new one: four rounds are owed
	_say(got == [3, 3, 3, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6], "another time inside the page: %s" % [got])
	m = _said([_page("abcdef", {rests = [[3, 20, false, false]]})])
	got = _letters(m, 30)
	_say(got.count(3) in range(20, 25) and got[-1] > 3, "a wait inside the page: %s" % [got])
	m = _said([_page("abcdefghijklmnopqrstuvwxyz", {rests = [[14, 20, true, false]]})])
	m.step(false)
	got = []
	for i in 6:
		m.step(i == 0)
		got.append(m._shown)
	_say(got == [7, 11, 14, 14, 14, 14] and m.up, "a press hurries it up to the wait, four letters a round: %s" % [got])
	var fights := _said([_page("abcdefghijklmnopqrstuvwxyz", {rests = [[14, 20, true, false]]})])
	fights.step(false)
	PortHair.in_fights = true
	got = []
	for i in 6:
		fights.step(i == 0)
		got.append(fights._shown)
	PortHair.in_fights = false
	_say(got == [7, 7, 11, 11, 14, 14], "in a fight a picture lasts two rounds, so four letters in every second one: %s" % [got])
	m.step(true)
	got = _letters(m, 3)
	m.step(true)
	_say(m._shown < 18, "behind the wait the page cannot be hurried again: %s, %d" % [got, m._shown])
	m = _said([_page("abcdefghijklmnop")])
	m.step(false)
	m.step(true)
	_letters(m, 5)
	_say(m._shown == 16 and m.up, "and it shows the whole page")
	m.step(true)
	_say(not m.up, "the next one goes on")
	m = _said([_page("abcdefghi", {faces = [[1, 0x203], [1, 0x204, 5]]})])
	m.step(false)
	var first := m.faces()
	_letters(m, 10)
	_say(first.size() == 1 and first[0][2] == 3 and m.faces().size() == 1 and m.faces().is_empty(), "a face inside the page comes with its letter")
	var people := PortPeople.new()
	people.message = _said([_page("abcdefghi")])
	people.sound = PortSound.new()
	people.message.step(false)
	_say(people.talks(1), "without a voice the letters move the mouth")
	people.message.step(false)
	_say(not people.talks(1), "not in a round without a new one")
	people.message = _said([_page("...?! 'A")])
	var moves := range(30).map(func(_i: int) -> bool:
		people.message.step(false)
		return people.talks(1))
	_say(moves.count(true) == 1 and people.message._shown == 8, "dots and other signs do not: %d of 8" % moves.count(true))
	people.message = _said([_page("abc")])
	people.message.step(false)
	people.message.spoken = true
	_say(not people.talks(1), "with a voice only the voice does")
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
