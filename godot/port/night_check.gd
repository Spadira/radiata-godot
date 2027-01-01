extends SceneTree
## The night that begins by itself at 23:59, and the clock that waits while somebody talks:
## godot --headless -s port/night_check.gd [-- DAYS SECONDS: only so many days running by themselves, or until the time is over]

var wrong := 0  # how many lines differ
var _cases := 0                    # and how many were tried
var _data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var _mods := Mods.new(_data.path_join("../mods"), false)  # as the game has them


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	_cases += 1
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## A game in this room at this hour, nothing drawn, its rounds ours to begin.
func _field(room: String, hour: float, day := 5) -> PortField:
	var f := PortField.new()
	root.add_child(f)
	f.people.show_figures = false
	f.set_physics_process(false)
	f.set_process(false)
	f.start(_data, _mods, room, 1)
	f.state.clock = day * PortState.DAY + int(hour * PortState.HOUR)
	f.people.days.new_day()
	f.people.begin_day()
	f.enter(room, 1)
	_rounds(f, 60)
	return f


## So many rounds of the game.
func _rounds(f: PortField, n: int) -> void:
	for i in n:
		f._physics_process(1.0 / 60)


## Until the night is over: [rounds until it began, rounds it took, how many of them the picture of the night was there]; -1 = it did not come.
func _night(f: PortField, most := 400) -> Array:
	var before := 0
	while not f.people.days.night and before < most:
		_rounds(f, 1)
		before += 1
	if before == most:
		return [-1, 0, 0]
	var long := 0
	var shown := 0
	while f.people.days.night and long < 2000:
		_rounds(f, 1)
		long += 1
		shown += int(not f.people.show.layers.pictures.is_empty()) if "pictures" in f.people.show.layers else 0
	return [before, long, shown]


## Day and time, as "6 0:01".
func _when(f: PortField) -> String:
	return "%d %s" % [f.state.clock / PortState.DAY, f.state.hour_text()]


## All tests, or only the days.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() > 1:
		_days(int(args[0]), int(args[1]))
	else:
		_midnight()
		_clock()
		_nobody()
		_skipped()
		_waits()
		_talks()
		_saves()
		_sleeps()
	print(preload("res://port/verdict.gd").line("night_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Nobody goes to bed. Jack keeps his place, the people get the plans of the new day.
func _midnight() -> void:
	var f := _field("a3", 23.9)
	var at := f.jack.at
	var music := [f.people.sound.piece, f.people.sound.playing]
	f.state.clock = 5 * PortState.DAY + 23 * PortState.HOUR + 58 * 3600
	var n := _night(f)
	print("     began after %d rounds, took %d" % [n[0], n[1]])
	tell("60 rounds from 23:58 to the night, a second for a minute", n[0] in range(58, 63), true)
	tell("he is up again at", f.state.clock - 6 * PortState.DAY < 5 * 3600 and f.state.clock > 6 * PortState.DAY, true)
	tell("in the same room, at the same place", [f.room.id, f.jack.at.distance_to(at) < 1], ["a3", true])
	_rounds(f, 60)
	tell("it is bright again and nothing holds him", [int(f.people.dark), f.state.flags[0x63], f.state.flags[0], f.state.flags[0x144]], [0, 0, 0, 0])
	print("     music before %s, after %s" % [music, [f.people.sound.piece, f.people.sound.playing]])
	tell("the room has its music", f.people.sound.playing >= 0 and f.people.sound.piece > 0, music[1] >= 0)
	var plans := 0
	var there := 0
	for one: PortPeople.One in f.people.ones.values():
		plans += int(one.plan != null)
		there += int(one.plan != null and one.room != PortPeople.NOWHERE)
	print("     %d have a plan for the new day, %d of them are somewhere at 0:02" % [plans, there])
	tell("people have plans", plans > 100, true)
	f.free()


## The clock over the black: it comes in at the upper left, stands there with its hand ticking while the day is made, and goes; at midnight and for a bed, not when a scene only sets the hour (order 0).
func _clock() -> void:
	for how in [1, 2, 0]:
		var f := _field("a3", 22)
		f.people.days.wake(0x0700, how)
		var seen := 0
		var ticks := 0
		var made := -1
		var day := f.state.clock / PortState.DAY
		var turn := 0.0
		var rounds := 0
		while f.people.days.night and rounds < 1000:
			_rounds(f, 1)
			rounds += 1
			var face: PortFlat.Piece = f.people.show.layers._all[0][0]
			if face.bits & PortLayers.SHOWN == 0 and face.at.y >= -224:
				seen += 1
				if made < 0 and f.state.clock / PortState.DAY != day:
					made = seen
			var hand: PortFlat.Piece = f.people.show.layers._all[0][1]
			ticks += int(not is_equal_approx(hand.turn, turn))
			turn = hand.turn
		print("     night %d: %d rounds, the clock whole for %d of them, the day made at %d, %d ticks" % [how, rounds, seen, made, ticks])
		tell("night %d: the clock stands in the picture before and after the new day is there" % how, [made > 60, seen - made in range(55, 70), ticks > 5] if how else [seen, ticks], [true, true, true] if how else [0, 0])
		f.free()


## While the clock is over the black nobody lives on, an order for a plan grows no older, and a creature of the old day is gone afterwards.
func _nobody() -> void:
	var f := _field("bf", 12)
	var p := f.people
	var beast := p._bring(4001, 0)
	beast.room = p.room
	var young: PortPeople.One = p.ones[47]
	f.people.days.wake(0x0c00, 2)
	while not f._sleeps:
		_rounds(f, 1)
	young.loads = 30
	var ran := 0
	while not f._made:
		ran += p.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.pc and r.kind not in [1, 3]).size()
		if f._slept == 90:
			tell("the order is as young as it was", young.loads, 30)
		_rounds(f, 1)
	tell("no script of anybody runs in the night", ran, 0)
	tell("the creature is gone", p.ones.get(4001) == beast, false)
	tell("and they live again", p.asleep, false)
	while p.days.night:
		_rounds(f, 1)
	_rounds(f, 60)
	tell("their scripts run", p.scripts.runs.any(func(r: PortScripts.Run) -> bool: return r.pc and r.kind not in [1, 3]), true)
	f.free()


## Midnight right behind a scene that is skipped: the skip ends there, so the clock is seen.
func _skipped() -> void:
	var f := _field("a3", 23.99)
	f.state.clock = 5 * PortState.DAY + PortState.LATEST - 1
	f.people.play_scene(502, 28, false)
	_rounds(f, 5)
	f.skip.hide_away()
	for i in 20000:
		if f.skip.state != PortSkip.RUNS:
			break
		if not f.people.days.night:                      # the scene sets the hour itself; it shall be nearly midnight whenever it ends
			f.state.clock = f.state.clock / PortState.DAY * PortState.DAY + PortState.LATEST - 1
		f.skip.round_of()
	tell("the skip ends at the night", [f.skip.why, f.people.days.night > 1, f._sleeps], ["night", true, null])
	f.free()


## A scene, a line of speech or a door at midnight: the clock is held until it is over.
func _waits() -> void:
	var f := _field("a3", 23.98)
	f.people.play_scene(502, 28, false)
	var busy := 0
	var over := 0
	while f.state.flags[0] and busy < 6000:
		_rounds(f, 1)
		busy += 1
		if busy % 12 == 0:
			f._talk = true
		over = maxi(over, f.state.second())
	print("     the scene took %d rounds, the clock came to %s" % [busy, _when(f)])
	tell("no night inside a scene", f.people.days.night if busy < 6000 else -1, 0)
	f.state.clock = 5 * PortState.DAY + PortState.LATEST - 60
	f.state.flags[0x63] = 1
	_rounds(f, 300)
	tell("nor while flag 63 is set", [f.people.days.night, _when(f)], [0, "5 23:58"])
	f.state.flags[0x63] = 0
	tell("but right afterwards", _night(f, 10)[0] in [1, 2], true)
	f.free()


## The clock stands while somebody talks to Jack, and goes on afterwards.
func _talks() -> void:
	var f := _field("bf", 12)
	var one: PortPeople.One
	for i in 1200:
		_rounds(f, 1)
		for o: PortPeople.One in f.people.ones.values():
			if o.actor and o.actor.shown and o.id <= 304 and o.calm == 0:
				f.jack.at = o.actor.at + Vector3(sin(o.actor.heading), 0, cos(o.actor.heading)) * 60
				f.jack.heading = o.actor.heading + PI
				f._talk = true
				_rounds(f, 1)
				if f.people.talking():
					one = o
					break
		if one:
			break
	if one:
		var was := f.state.clock
		_rounds(f, 60)
		tell("the clock stands in a talk with %s" % f.people.names.get(str(one.id), one.id), f.state.clock - was, 0)
		for i in 900:
			if not f.people.talking():
				break
			f._talk = i % 15 == 0
			_rounds(f, 1)
		_rounds(f, 2)
		was = f.state.clock
		_rounds(f, 60)
		tell("and goes on afterwards", f.state.clock - was, 3600)
	else:
		tell("somebody to talk to was found", false, true)
	f.free()


## Saved at 23:58 and loaded: the night comes all the same, once.
func _saves() -> void:
	var f := _field("a3", 23.97)
	var kept: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(f)))
	f.free()
	var g := PortField.new()
	root.add_child(g)
	g.people.show_figures = false
	g.set_physics_process(false)
	g.set_process(false)
	g.start(_data, _mods, "a3", 1)
	tell("the saved game can be loaded", PortSave.give(g, kept), true)
	var n := _night(g)
	tell("after loading at 23:58 the night comes", [n[0] > 0, _when(g).get_slice(" ", 0)], [true, "6"])
	tell("and only once", _night(g, 600)[0], -1)
	g.free()


## Going to bed before midnight, and right after it.
func _sleeps() -> void:
	var f := _field("a3", 22)
	f.people.days.wake(0x0700, 1)
	_night(f)
	tell("to bed at 22:00, up at seven the next day", _when(f), "6 07:00")
	f.state.clock = 6 * PortState.DAY + PortState.LATEST - 60
	_night(f)
	tell("midnight by itself", _when(f).get_slice(" ", 0), "7")
	f.people.days.wake(0x0700, 1)
	_night(f)
	tell("to bed right after midnight: the day is slept through, as in the original", _when(f), "8 07:00")
	f.free()


## Days on end in rooms of the town, Jack stands about: turbo is only more of these rounds in a picture.
func _days(days: int, seconds: int) -> void:
	var f := _field("a3", 6, 1)
	var began := Time.get_ticks_msec()
	var rooms := ["a3", "bf", "9f", "1f5", "a0", "6e"]
	var nights := 0
	var rounds := 0
	var last := f.state.clock / PortState.DAY
	var worst := 0.0
	while nights < days and Time.get_ticks_msec() - began < seconds * 1000:
		var t := Time.get_ticks_usec()
		_rounds(f, 1)
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		rounds += 1
		if f.state.flags[0] and rounds % 12 == 0:
			f._talk = true
		var day := f.state.clock / PortState.DAY
		if day != last:
			nights += 1
			_cases += 1
			wrong += int(day != last + 1)
			last = day
			var plans := 0
			var lost := 0
			for one: PortPeople.One in f.people.ones.values():
				plans += int(one.plan != null)
				lost += int(one.actor != null and (not one.actor.at.is_finite() or one.actor.at.length() > 100000))
			print("     %s in %s: %d with a plan, %d lost, %d scripts, room %s" % [_when(f), f.room.id, plans, lost, f.people.scripts.runs.size(), f.room.id])
			wrong += lost
		if rounds % 7200 == 0 and not f.state.flags[0] and not f.state.flags[0x63] and not f.people.days.night:
			f.enter(rooms[rounds / 7200 % rooms.size()], 1)
	print("%d nights in %d rounds, %.0f s, longest round %.0f ms, at the end %s" % [nights, rounds, (Time.get_ticks_msec() - began) / 1000.0, worst, _when(f)])
