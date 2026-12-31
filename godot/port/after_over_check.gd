extends SceneTree
## Game over, and on from a saved game:  -s port/after_over_check.gd     (no pictures; about 15 s)
## A game is saved, a creature defeats Jack, the title comes by itself, "Load" brings the saved game back, and a next fight can be won.

var wrong := 0  # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## Nothing drawn, no sound, and the rounds are ours to begin.
func _quiet(f: PortField) -> void:
	f.people.show_figures = false
	f.set_physics_process(false)
	f.set_process(false)
	f.people.message.sound = null


## The title or the game that is there now, null = none.
func _find(kind: Variant) -> Node:
	for n in root.get_children():
		if is_instance_of(n, kind) and not n.is_queued_for_deletion():
			return n
	return null


## Rounds until it is so, at most so many; -1 = never. Every half second a button is pressed; strikes: in a fight he strikes with it.
func _until(f: PortField, until: Callable, most: int, strikes: bool) -> int:
	for i in most:
		if until.call():
			return i
		if i % 30 == 29:
			if f.fight and strikes:
				f.fight.strike = true
			f._talk = not f.fight or f.showing != null or f._lost
		f._physics_process(1.0 / 60)
	return -1


## Orders a fight against one creature, by the rules of the wild, and waits for it.
func _fight(f: PortField) -> void:
	var days := f.people.days
	days.back = f.people.room
	f.state.after = [0, 0]
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	days.against(1023, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	_until(f, func() -> bool: return f.fight != null, 10, false)


## Pictures until it is so, for ten seconds at most: a page that goes into the dark needs them, however fast they come.
func _pictures(until: Callable) -> void:
	var end := Time.get_ticks_msec() + 10000
	while not until.call() and Time.get_ticks_msec() < end:
		await process_frame


## The whole check, in the order told above.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortSave.folder = "user://after_over_check"
	PortSave.cards = "user://no_card"
	var f := PortField.new()
	f.fights = true
	root.add_child(f)
	f.start(data, Mods.new("", false), "a3", 1)
	_quiet(f)
	f.hand_out()
	f.state.party = [[1, false]]
	PortRecords.set_value(f.state, data, 1, 6, 777)
	f.state.set_flag(0x1234, 0, 1)
	f.enter("1f5", 1)
	_say(PortSave.write(1, PortSave.take(f)) == "", "saved in room %s" % f.room.id)
	f.state.set_flag(0x1234, 0, 0)
	f.enter("a3", 1)
	_fight(f)
	f.fight.led.values.record["hp"] = 1
	f.fight.led.values.record["def"] = 0
	f.fight.forbidden = 0xffff
	var n := _until(f, func() -> bool: return _find(PortTitle) != null, 6000, false)
	_say(n > 0, "defeated, and the title comes by itself after %d rounds" % n)
	await process_frame
	await process_frame
	var t: PortTitle = _find(PortTitle)
	_say(_find(PortField) == null, "the lost game is gone")
	t.list.at = 2
	t.act("yes")
	_say(t.above is PortSavePage, "Load opens the page")
	t.above.act("yes")
	if t.above and t.above.above:
		t.above.above.act("yes")
	if t.above is PortSavePage and (t.above as PortSavePage).told:
		t.above.act("yes")                                                 # "Loading complete."
	await _pictures(func() -> bool: return _find(PortField) != null)       # the page goes into the dark first
	await process_frame
	f = _find(PortField)
	_say(f != null and _find(PortTitle) == null, "the saved game is there, the title gone")
	if f:
		_quiet(f)
		_say(f.room.id == "1f5" and f.state.flag(0x1234, 0) == 1 and PortRecords.value(f.state, data, 1, 6) == 777 and int(PortRecords.of(f.state, data, 1)["hp"]) > 1, "room %s, flag, %d of money, %d HP" % [f.room.id, PortRecords.value(f.state, data, 1, 6), PortRecords.of(f.state, data, 1)["hp"]])
		_until(f, func() -> bool: return false, 120, false)
		_say(not f.state.flags[0] and not f._lost, "Jack can walk")
		_fight(f)
		_say(f.fight != null, "the next fight begins")
		if f.fight:
			for x in f.fight.fighters:
				if x.side:
					x.values.record["hp"] = 1
			n = _until(f, func() -> bool: return f.fight == null, 6000, true)
			_say(n > 0 and f.people.days.last_fight & 0xf00 == 0x100, "and is won: %x after %d rounds" % [f.people.days.last_fight, n])
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
