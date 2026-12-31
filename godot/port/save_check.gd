extends SceneTree
## Saving and loading, without pictures:  -s port/save_check.gd -- [FOLDER with saved games of the original]
## A game is played for some hours, saved, loaded in a fresh field, and both go on through the same rooms, hours and nights: what they hold must stay the same.
## Then damaged files, the flag where one saves and sleeps, and the page itself.

const WALK := [["1f8", 0.6], ["1f5", 2.0], ["a3", 3.0], ["", -1.0], ["1f", 1.5], ["1f5", 4.0], ["", -1.0], ["139", 2.0]]      # room and hours; -1 = a night

const SCENE := [502, 27]            # a short one

var failed := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var mods := Mods.new(data.path_join("../mods"), false)  # as the game has them


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Nothing drawn, and the rounds are ours to begin.
func _quiet(field: PortField) -> PortField:
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	return field


## So many rounds of the game.
func _rounds(field: PortField, n: int) -> void:
	for i in n:
		field._physics_process(1.0 / 60)


## Rooms, hours and nights, with the same dice for everybody.
func _play(field: PortField, from: int, to: int) -> void:
	for i in range(from, to):
		seed(1000 + i)
		if WALK[i][1] < 0:
			field.people.days.wake(0x0700, 0)
			_rounds(field, 60)
		else:
			field.enter(WALK[i][0], 1)
			_rounds(field, 60)
			for k in 4:
				field.state.clock += int(WALK[i][1] * PortState.HOUR / 4)
				field.people.follow_clock(false)              # as a script does that sets the clock on
				_rounds(field, 20)


## Where two games differ. Variable 0 is always chance, 1 scrap paper of nearly every script.
func _apart(a: Dictionary, b: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in a.state:
		var x: Variant = JSON.to_native(a.state[k])
		var y: Variant = JSON.to_native(b.state[k])
		if x is PackedByteArray or x is PackedInt32Array:
			for i in x.size():
				if x[i] != y[i] and not (k == "vars" and i < 2) and not (k == "flags" and i <= PortSave.FLEETING):      # marks of doors in use are forgotten
					out.append("%s %x: %d, %d" % [k, i, x[i], y[i]])
		elif x != y:
			out.append("%s: %s, %s" % [k, str(x).left(80), str(y).left(80)])
	for who: String in a.plans:
		if a.plans[who] != b.plans[who]:
			out.append("plan of %s: %s, %s" % [who, a.plans[who], b.plans[who]])
	var x: Dictionary = JSON.to_native(a.book)
	var y: Dictionary = JSON.to_native(b.book)
	for who: int in x:
		for n: int in x[who]:
			if n != PortPeople.JUST_LOADED and x[who][n] != y.get(who, {}).get(n, 0):
				out.append("value %x of %d: %d, %d" % [n, who, x[who][n], y.get(who, {}).get(n, 0)])
	if a.room != b.room:
		out.append("room")
	return out


## Person -> [room, piece of the day]. Guests of scenes are left out.
func _where(field: PortField) -> Dictionary:
	var out := {}
	for one: PortPeople.One in field.people.ones.values():
		if not one.guest and one.id != PortDays.EVENT:
			out[one.id] = [one.room, one.piece]
	return out



## The mark of the party (whose card has the sign, who leads the side in a fight) out of a saved game of the original: the file is copied, with another party in it.
## Each case: [who, bits] for the five places (bit 0 the mark, bit 1 must stay), and who has the mark then (Save_Apply).
func _mark_of_the_party(path: String) -> void:
	var copy := "user://save_check/original_party"
	for c: Array in [
			[[[1, 0], [2, 3], [3, 0], [0, 0], [0, 0]], 2, "Ganz has it"],
			[[[1, 1], [2, 2], [0, 0], [0, 0], [0, 0]], 1, "Jack has it"],
			[[[1, 0], [2, 0], [0, 0], [0, 0], [0, 0]], 0, "nobody has it"],
			[[[1, 0], [2, 0], [3, 0], [8, 0], [20, 1]], 0, "on the fifth it is lost"],
			[[[1, 0], [0, 0], [3, 0], [8, 0], [20, 1]], 20, "an empty place before him makes him the fourth"]]:
		var b := FileAccess.get_file_as_bytes(path)
		PortSaveOriginal._plain(b, PortSaveOriginal.STRETCHES)
		for i in 5:
			b.encode_u16(PortSaveOriginal.SAVED + 0x834 + 4 * i, c[0][i][0])
			b[PortSaveOriginal.SAVED + 0x836 + 4 * i] = c[0][i][1]
		b.encode_u32(0x2b274, PortSaveOriginal._checksum(b.slice(0x2b278, 0x2b298), PortSaveOriginal._checksum(b.slice(0, 0x2b274))) ^ 0xffffffff)
		PortSaveOriginal._plain(b, PortSaveOriginal.STRETCHES)
		DirAccess.make_dir_recursive_absolute(copy.get_base_dir())
		var file := FileAccess.open(copy, FileAccess.WRITE)
		file.store_buffer(b)
		file.close()
		var d := PortSaveOriginal.read(copy, data)
		_say(d and JSON.to_native(d.state.marked) == c[1], "the party's mark out of a game of the original: %s (%s)" % [c[2], JSON.to_native(d.state.marked) if d else "not read"])
	DirAccess.remove_absolute(copy)


## All tests, one after the other.
func _go() -> void:
	await process_frame
	PortSave.folder = "user://save_check"
	var began := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var olds := PortSaveOriginal.files(args[0]) if args else PackedStringArray()
	for path in olds:
		var d := PortSaveOriginal.read(path, data)
		_say(d and PortSave.sound(d), "%s read" % path.get_file())
		if d:
			var things: Dictionary = JSON.to_native(d.state.things)
			print("       room %s, level %d, day %d, %s, %d flags, Jack: money %d, %d different things, wears %s" % [d.room, d.level, int(JSON.to_native(d.state.clock)) / PortState.DAY + 1, d.date, (JSON.to_native(d.state.flags) as PackedByteArray).count(1),
					JSON.to_native(d.book)[1].get(6, 0), things[1].size(), JSON.to_native(d.state.worn).get(1, {}).keys()])
	# a game that has seen something
	var a: PortField
	if olds:
		a = _quiet(PortSave.go_on(root, PortSaveOriginal.read(olds[mini(4, olds.size() - 1)], data), data, mods))
	else:
		a = PortField.new()
		root.add_child(a)
		_quiet(a)                                        # only in the tree: coming in gives him his own rounds back
		a.start(data, mods, "a3", 1)
		a.hand_out()
		a.people.begin_day()                             # in a new game nobody has a plan before the things are given out: what a plan has them wear comes after the armour
	if olds:
		_mark_of_the_party(olds[mini(4, olds.size() - 1)])
		var book := a.people._book
		var odd := a.people.ones.values().filter(func(one: PortPeople.One) -> bool: return not one.guest and (one.number != 0) != bool(book.get(one.id, {}).get(PortPeople.JUST_LOADED, 0)))
		_say(not odd, "\"just loaded\" is noted for whoever has a plan of the day, and for nobody else: %s" % [odd.map(func(one: PortPeople.One) -> int: return one.id)])
	_play(a, 0, 3)
	a.jack.enter(a.ground, a.jack.at + Vector3(20, 0, 30), 1.0)
	var wrong := PortSave.write(7, PortSave.take(a))
	_say(wrong == "", "written " + wrong)
	var before := Time.get_ticks_msec()
	var b := PortSave.go_on(root, PortSave.read(7), data, mods)
	_say(b != null, "loaded in %d ms, the file has %d kB" % [Time.get_ticks_msec() - before, FileAccess.get_file_as_bytes(PortSave.path_of(7)).size() / 1024])
	if not b:
		_end()
		return
	_quiet(b)
	_say(b.jack.at.distance_to(a.jack.at) < 0.01 and b.jack.heading == a.jack.heading, "he stands where he stood")
	var gone := range(1, 0x62).filter(func(n: int) -> bool: return a.state.flags[n] != 0)
	_say(gone.all(func(n: int) -> bool: return b.state.flags[n] == 0), "flags 1 to 61, marks of doors in use, are forgotten in loading, as by the original: %s" % [gone])
	for step in range(3, WALK.size() + 1):
		var apart := _apart(PortSave.take(a), PortSave.take(b))
		var here := _where(a)
		var there := _where(b)
		var moved := here.keys().filter(func(who: int) -> bool: return here[who] != there[who])
		_say(not apart, "after %s: %d differences %s" % [["loading", WALK[step - 1]][int(step > 3)], apart.size(), "; ".join(apart.slice(0, 12))])
		_say(not moved and here.size() > 200, "       %d people, in another room or part of the day: %d %s" % [here.size(), moved.size(), moved.slice(0, 8).map(func(who: int) -> String: return "%d %s %s" % [who, here[who], there[who]])])
		if step < WALK.size():
			_play(a, step, step + 1)
			_play(b, step, step + 1)
	await _files(a)
	_anywhere(a)
	await _flag(b)
	print("%d ms" % (Time.get_ticks_msec() - began))
	_end()


## One value damaged at a time, the rest whole: it must not load, and must leave the game it was meant for as it was. Then the last good file has to outlive a damaged one.
func _damage(a: PortField, whole: String) -> void:
	var ways := {
		"flags of a wrong kind": func(d: Dictionary) -> void: d.state.flags = JSON.from_native("nothing"),
		"half of the flags": func(d: Dictionary) -> void: d.state.flags = JSON.from_native(a.state.flags.slice(0, 4096)),
		"too few variables": func(d: Dictionary) -> void: d.state.vars = JSON.from_native(a.state.vars.slice(0, 9)),
		"no clock": func(d: Dictionary) -> void: d.state.erase("clock"),
		"a party of names": func(d: Dictionary) -> void: d.state.party = JSON.from_native(["Jack"]),
		"things without owners": func(d: Dictionary) -> void: d.state.things = JSON.from_native({1: 5}),
		"a plan that is a word": func(d: Dictionary) -> void: d.plans[d.plans.keys()[-1]] = "home",
		"a plan of two numbers": func(d: Dictionary) -> void: d.plans[d.plans.keys()[-1]] = [1, 2],
		"a book that is a list": func(d: Dictionary) -> void: d.book = JSON.from_native([1]),
		"days without a place to go back to": func(d: Dictionary) -> void: d.days = JSON.from_native({back = "x"}),
		"a last fight that is a word": func(d: Dictionary) -> void: d.days = JSON.from_native({last_fight = "x"}),
		"a date that is a list": func(d: Dictionary) -> void: d.date = ["2026"],
		"a date that is a number": func(d: Dictionary) -> void: d.date = 2026,
		"a plan of nobody": func(d: Dictionary) -> void: _rename_plan(d, "2", "unknown"),
		"a person's number with more behind it": func(d: Dictionary) -> void: _rename_plan(d, "2", "2x"),
		"a person's plan twice": func(d: Dictionary) -> void: d.plans["02"] = d.plans["2"],
		"no room": func(d: Dictionary) -> void: d.room = "",
		"music without numbers": func(d: Dictionary) -> void: d.music = [],
		"music of one number": func(d: Dictionary) -> void: d.music = [2],
		"music of words": func(d: Dictionary) -> void: d.music = ["2", "7"],
	}
	var before := JSON.stringify(PortSave.take(a).state)
	for what: String in ways:
		var d: Dictionary = JSON.parse_string(whole)
		ways[what].call(d)
		_say(not PortSave.give(a, d) and JSON.stringify(PortSave.take(a).state) == before, "%s: not loaded, and nothing is changed" % what)
	var path := PortSave.path_of(7)
	var good := FileAccess.get_file_as_string(path + ".old")
	for what: String in ways:                            # the same as files: the one before is read and stays, byte for byte
		var d: Dictionary = JSON.parse_string(whole)
		ways[what].call(d)
		FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(d))
		var back := JSON.stringify(PortSave.read(7)) == JSON.stringify(JSON.parse_string(good))
		var found := PortSave.newest() == 7
		var again := PortSave.write(7, PortSave.take(a)) == "" and FileAccess.get_file_as_string(path + ".old") == good
		_say(back and found and again, "%s, as a file: the one before is read %s, Continue finds it %s, it stays after saving %s" % [what, back, found, again])
		FileAccess.open(path + ".old", FileAccess.WRITE).store_string(good)
	FileAccess.open(path, FileAccess.WRITE).store_string("{ damaged")
	_say(PortSave.write(7, PortSave.take(a)) == "" and FileAccess.get_file_as_string(path + ".old") == good, "saved over a damaged file: the last good one stays")
	_say(FileAccess.get_file_as_string(path + ".damaged") == "{ damaged" and not PortSave.read_file(path).is_empty(), "the damaged one is laid aside, the new one can be read")
	DirAccess.remove_absolute(path + ".damaged")
	FileAccess.open(path, FileAccess.WRITE).store_string("{ damaged")


## Files of older versions, which did not have everything yet: they load, with what a new game has.
func _older(whole: String) -> void:
	var path := PortSave.path_of(7)
	for name: String in ["music", "rounds", "date", "days"]:
		var d: Dictionary = JSON.parse_string(whole)
		(d.state if name == "rounds" else d).erase(name)
		FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(d))
		d = PortSave.read_file(path)
		_say(not d.is_empty(), "without %s: it can be read" % name)
		if not d:
			continue
		var h := PortSave.head(d)
		_say(h.get("room", "") == d.room and h.get("rounds", -1) == (0 if name == "rounds" else int(JSON.to_native(d.state.rounds))), "without %s: the list shows it, with %s rounds" % [name, h.get("rounds", "no")])
		var there := PortSave.go_on(root, d, data, mods)
		_say(there != null and there.room.id == d.room, "without %s: it can be loaded" % name)
		if there:
			_quiet(there).free()
	var d: Dictionary = JSON.parse_string(whole)
	d.state.erase("rounds")
	var flags: PackedByteArray = JSON.to_native(d.state.flags)
	flags[0x6a5] = 1                                     # a link that was learned: a new game takes it over
	d.state.flags = JSON.from_native(flags)
	d["anew"] = true
	var strong := PortSave.go_on(root, d, data, mods)
	_say(strong != null and strong.state.rounds == 0 and strong.state.flags[0x6a5] == 1, "without rounds: strong from the start begins, with 0 rounds and what is taken over")
	if strong:
		_quiet(strong).free()


## Whether a game begins anew is what the player answers now, whatever the file says.
func _anew(whole: String) -> void:
	var path := PortSave.path_of(7)
	for case in 3:                                       # not finished; finished and going on; finished and strong from the start
		var d: Dictionary = JSON.parse_string(whole)
		d["anew"] = true
		var flags: PackedByteArray = JSON.to_native(d.state.flags)
		flags[PortAgain.FINISHED] = int(case > 0)
		d.state.flags = JSON.from_native(flags)
		FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(d))
		var page := PortSavePage.to_load(data)
		root.add_child(page)
		var got := []
		PortAgain.choose(page, PortSave.read(7), data, func(answer: Dictionary) -> void: got.append(answer))
		if page.above:
			page.above.list.at = int(case == 2)
			page.act("yes")
			await process_frame
		_say(got.size() == 1 and bool(got[0].get("anew", false)) == (case == 2), "a file that says it begins anew, %s: %s" % [["not finished", "finished, Continue", "finished, Strong from Start"][case], "anew" if got and got[0].get("anew", false) else "goes on"])
		page.free()
	FileAccess.open(path, FileAccess.WRITE).store_string("{ damaged")


## Somebody's plan under another name.
func _rename_plan(d: Dictionary, from: String, to: String) -> void:
	d.plans[to] = d.plans[from]
	d.plans.erase(from)


## Damaged files, and that the place can be used again.
func _files(a: PortField) -> void:
	var path := PortSave.path_of(7)
	var whole := FileAccess.get_file_as_string(path)
	var kept := JSON.stringify(PortSave.read(7))
	var changed := PortSave.take(a)
	changed.heading = 0.5
	PortSave.write(7, changed)
	FileAccess.open(path, FileAccess.WRITE).store_string(whole.left(whole.length() / 2))
	_say(PortSave.read_file(path).is_empty() and JSON.stringify(PortSave.read(7)) == kept, "a file cut in half: the one before it is taken")
	for junk: String in ["", "[]", "{}", "null", "\u0001{", whole.replace("\"version\": 1", "\"version\": 99"), whole.replace("\"flags\"", "\"flogs\"")]:
		FileAccess.open(path, FileAccess.WRITE).store_string(junk)
		if not PortSave.read_file(path).is_empty() or PortSave.go_on(root, PortSave.read_file(path), data, mods):
			_say(false, "junk taken for a game: " + junk.left(20))
	_damage(a, whole)
	_older(whole)
	await _anew(whole)
	DirAccess.remove_absolute(path + ".old")
	_say(PortSave.used(7) and PortSave.read(7).is_empty(), "a damaged file alone is shown as damaged")
	DirAccess.remove_absolute(path)
	_say(PortSave.write(7, PortSave.take(a)) == "" and not FileAccess.file_exists(path + ".new"), "and the place can be used again")
	var room_gone: Dictionary = PortSave.read(7)
	room_gone.room = "ffff"
	_say(PortSave.go_on(root, room_gone, data, mods) == null, "a room that is not there: no game, no crash")
	PortActor.walker = Callable()
	PortPull.view = Callable()
	a.people.is_the_game()
	_say(PortActor.walker.get_object() == a.people and PortPull.view.is_valid(), "after a load that failed figures ask the game that goes on")


## The game as it comes back out of a file.
func _through_file(field: PortField) -> Dictionary:
	PortSave.write(9, PortSave.take(field))
	return PortSave.read(9)


## Saved and loaded where he stands: the same place, hour, story; then both go on for five seconds without a fight of the first moment.
func _same(field: PortField, what: String) -> void:
	_say(field.may_open_menu(), "%s: the menu opens" % what)
	var there := _quiet(PortSave.go_on(root, _through_file(field), data, mods))
	var apart := _apart(PortSave.take(field), PortSave.take(there))
	_say(there.jack.at.distance_to(field.jack.at) < 0.5 and absf(angle_difference(there.jack.heading, field.jack.heading)) < 0.001 and there.room.id == field.room.id, "   the same place and heading, %.2f off" % there.jack.at.distance_to(field.jack.at))
	_say(not apart, "   the same hour and story, differences: %s" % "; ".join(apart.slice(0, 8)))
	var beasts := there.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor is PortBeast and o.actor.shown)
	for o: PortPeople.One in beasts:                         # the worst: they all stand on him
		o.actor.at = there.jack.at
	var fights := -1
	for i in 170:
		_rounds(there, 1)
		if there.people.days.fighting or there.fight:
			fights = i
			break
	_say(fights < 0, "   %d creatures, all put onto him: %s" % [beasts.size(), "no fight in the first three seconds" if fights < 0 else "a fight after %d rounds" % fights])
	there.free()


## In rooms of several kinds, outdoors among creatures, right before and right after a scene; and never within one.
func _anywhere(field: PortField) -> void:
	var seen := 0
	for id: String in ["a3", "1f5", "1f8", "139", "1f", "15"]:
		field.enter(id, 1)
		_rounds(field, 60)
		for i in 40:                                          # somebody may be talking at the door
			if field.may_open_menu():
				break
			_rounds(field, 30)
		field.jack.heading = 1.0
		_same(field, "room " + id)
	for id in DirAccess.get_directories_at(data.path_join("rooms")):
		if seen == 3 or not FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)) or id.hex_to_int() > 0x130 or not field.enter(id, 1):
			continue
		_rounds(field, 15)                                   # the room gets bright in ten
		if field.may_open_menu() and field.people.ones.values().any(func(o: PortPeople.One) -> bool: return o.actor is PortBeast and o.actor.shown and int(o.id) & 0xffff > 1000):
			seen += 1
			_same(field, "creatures, room " + id)
		field.people.days.fighting = false
	_say(seen == 3, "rooms with creatures: %d" % seen)
	field.enter("a3", 1)
	_rounds(field, 60)
	_same(field, "right before a scene")
	field.people.play_scene(SCENE[0], SCENE[1], false)
	var shut := 0
	var open := 0
	for i in 3000:
		_rounds(field, 1)
		if field.state.flags[0]:
			shut += 1
			open += int(field.may_open_menu())
		elif shut:
			break
	_say(shut > 0 and open == 0, "within the scene the menu never opens (%d rounds, %d open)" % [shut, open])
	for i in 60:
		if field.may_open_menu():
			break
		_rounds(field, 30)
	_same(field, "right after it, room %x" % field.people.room)


## Jack's room at the castle: the bed asks, saves, and lets him sleep.
func _flag(field: PortField) -> void:
	field.set_meta("pages", true)
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	field.state.flags[3] = 1                                 # somebody goes through door 3 while the game is saved away from a bed
	var at_bed := PortMenu.at_bed(field)
	var later := PortSave.go_on(root, _through_file(field), data, mods)
	_say(not at_bed and later and later.state.flags[3] == 0, "saved while somebody goes through a door: the door is free after loading")
	later.free()
	field.state.flags[3] = 0
	field.state.vars[73] = 0xa3
	for one: PortPeople.One in field.people.ones.values():      # nobody stands in the way and talks
		field.people.give_plan(one, 0, 255)
	field.enter("a3", 1)
	_rounds(field, 60)
	_say(not PortMenu.at_bed(field) and field.may_open_menu(), "away from the bed the menu opens, and so one can save")
	_onto(field, 101)
	field.jack.heading = PI / 2
	field.state.clock_stands = false
	_rounds(field, 30)
	_say(PortMenu.at_bed(field) and PortSave.take(field).by_bed, "beside it the game knows that he is there")
	field.state.flags[5] = 1
	var by_bed := PortSave.go_on(root, _through_file(field), data, mods)
	_say(by_bed and by_bed.state.flags[5] == 0 and by_bed.state.vars[73] == field.state.vars[73], "saved beside it too, and variable 73 is the same")
	by_bed.free()
	field.state.flags[5] = 0
	DirAccess.remove_absolute(PortSave.path_of(1))
	for turn in 2:                                           # 0 saves, 1 sleeps
		field.press_talk()
		for i in 40:
			_rounds(field, 10)
			if field.people.message.up:
				break
		_say(field.people.message.up, "the bed asks: " + field.people.message._text.text.replace("\n", ", "))
		_rounds(field, 60)
		if turn == 0:
			field.press_talk()
			_rounds(field, 120)
			_say(field.page is PortSavePage, "the page for saving is open")
			if field.page:
				field.page.list.at = 0
				field.page.act("yes")
				_say(field.page.above is PortQuestion and field.page.above.list.at == 1, "asked before saving, the hand at No")
				field.page.above.act("up")
				field.page.above.act("yes")
				await process_frame
				_say(field.page.saved, "it says that it is saved")
				field.page.act("no")
				_say(field.page != null and not field.page.saved, "the list goes on")
				field.page.act("no")
				for i in 200:                                # it gets black first
					if field.page == null:
						break
					await process_frame
			_say(field.page == null and not PortSave.read(1).is_empty(), "saved, and the page is closed")
			var called := PortSave.name_of(PortSave.head(PortSave.read(1)), data)
			_say(called == PortPage.said(data, "beds", field.state.vars[PortSave.BED]) and field.state.vars[PortSave.BED] == 5, "saved by the bed it has the bed's name: " + called)
			var elsewhere := PortSave.name_of(PortSave.head(PortSave.take(field)), data)
			_say(elsewhere == PortPage.said(data, "rooms", "a3"), "saved by the menu or by itself it has the room's: " + elsewhere)
			_rounds(field, 120)
			_say(field.state.flags[0] == 0, "he can walk again")
			var again := PortSave.go_on(root, PortSave.read(1), data, mods)
			_say(again != null and again.state.flags[0] == 0 and again.jack.at.distance_to(field.jack.at) < 1, "loaded: he stands beside the bed and can walk")
			if again:
				again.free()
		else:
			var day := field.state.clock / PortState.DAY
			var hour := field.state.hour_text()
			field._talk_way = 1
			_rounds(field, int(PortMessage.PEN_GOES) + 2)      # no button counts while the pen is on its way
			field.press_talk()
			_rounds(field, 60)
			field.press_talk()                                # Yes
			for i in 60:
				_rounds(field, 30)
				if field.state.clock / PortState.DAY != day and field.state.flags[0] == 0:
					break
			_say(field.state.clock / PortState.DAY == day + 1 and field.state.flags[0] == 0, "slept from day %d %s to day %d %s, awake: %s" % [day + 1, hour, field.state.clock / PortState.DAY + 1, field.state.hour_text(), field.state.flags[0] == 0])


## Puts him onto the piece of floor with this event.
func _onto(field: PortField, area: int) -> void:
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1 or p.off:
			continue
		for t: PackedFloat32Array in p.tri:
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			field.ground.under(at)
			for k in 3:
				if field.ground.event >> 8 * k & 255 == area:
					field.jack.enter(field.ground, at, 0)
					return


## Prints the count and ends.
func _end() -> void:
	print("%d WRONG" % failed)
	OS.kill(OS.get_process_id())
