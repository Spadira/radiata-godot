extends SceneTree
## The marks in the scripts of day plans (kind 2, a share of this part of the day): whoever passes one has his own clock set to it and the way behind it is measured
## from it to the next (Cmdf0_Label 002dd280, Plan_SetPercent 00389cd0), and a way that begins in the middle begins at the right place (Cmd2a_Walk 002d24b0).
## Points 442, 447, 448, 457, 458 and 463 of docs/differences.md. Run: --headless -s port/day_marks_check.gd

const WALKS := 6                   # so many people are followed
const MOST := 12000                # rounds each may need for half his way
const CONRAD := 26                 # two of his ways begin behind a mark in the middle

var wrong := 0                     # faults
var f: PortField
var _helped := 0                   # how many of those who were followed


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Room a9 without pictures, moved by hand; then every case.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://day_marks_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	f = PortField.new()
	root.add_child(f)
	f.start(data, Mods.new(data.path_join("../mods"), false), "a9", 1)
	f.set_physics_process(false)
	f.set_process(false)
	f.people.show_figures = false
	await _walks()
	_begins()
	_whole()
	_sets_out()
	await _follows()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A line of the answer: right, or WRONG and counted.
func _say(good: bool, text: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", text])


## All people anew as the clock stands, Jack in this room.
func _at(id: String, clock: int) -> void:
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock = clock
	f.people.begin_day()
	f.enter(id, 1)


## The marks of kind 2 in somebody's script, in percent.
func _marks(one: PortPeople.One, piece: int) -> Array:
	var words: Array = f.people.words_of(4, piece, one.id)
	if not words:
		return []
	var r := PortScripts.open(words, 4, piece, one.id)
	return Array(r.labels()).filter(func(l: int) -> bool: return int(r.words[l]) >> 28 & 7 == 2).map(func(l: int) -> float: return (int(r.words[l]) >> 8 & 0xfffff) / 100.0)


## People who begin a way behind a small mark in front of Jack: after half of it his clock shows as much, and he neither hurries nor counts as late.
func _walks() -> void:
	var seen := 0
	for hour in range(6, 21):
		_at("a9", hour * PortState.HOUR)
		var some := []
		for one: PortPeople.One in f.people.ones.values():
			if one.id != PortDays.EVENT and one.kind == 4 and one.piece and one.ends - one.begins >= PortState.HOUR / 2 and one.begins > 0:
				var m := _marks(one, one.piece)
				if m.any(func(x: float) -> bool: return x > 0 and x < 5):
					some.append([one, one.piece, one.begins, one.room])
		for x: Array in some:
			if seen == WALKS:
				break
			if await _walk(x[0], x[1], x[2], "%x" % x[3]):
				seen += 1
				break                                    # another hour, another one
		if seen == WALKS:
			break
	_say(seen > 0 and _helped * 2 < seen, "%d people were followed, %d of them went through others for a while" % [seen, _helped])


## A way of two points, of which only the first names a movement: whoever is put on the first walks to the second (63:1.19 and 18 more; Mover_StartRoute 0029b190, points 457 and 463).
func _sets_out() -> void:
	for one: PortPeople.One in f.people.ones.values():
		if not one.actor or one.id == PortDays.EVENT:
			continue
		var a := one.actor
		f.people.scripts.stop_all_of(one.id)
		a.held = false
		var goal := a.at + Vector3(0, 0, 300)
		a.walls = false
		a.go([[a.at, 1.0, 40.0, 3, 0, 0], [goal, 1.0, 40.0, 0, 0, 0]], true)
		a.moves.now = 0
		a.usual(1)                                       # as one stands who has just been made
		a.set_out(0, true)
		var rounds := 0                                  # until he is at the end; what he does then is for his script to say
		while rounds < 900 and a.to >= 0:
			a.live()
			rounds += 1
		_say(a.to < 0, "person %d on a way of 300 cm whose last point names no movement: %s after %d rounds" % [one.id, "arrived" if a.to < 0 else "still on it", rounds])
		var route := []                                  # four pieces of 100 cm; the third point is no place to begin
		for k in 5:
			route.append([a.at + Vector3(0, 0, 100 * k), 1.0, 40.0, 3, int(k == 2), 0])
		for x: Array in [[true, 0, 40, 3], [true, 0, 30, 2], [false, 0, 40, 2], [true, 1, 40, 4], [false, 1, 60, 4]]:      # put, past, percent, the point he goes to
			a.go(route, true)
			a.set_out(x[2], x[0], x[1])
			_say(a.to == x[3], "%d percent of five points, %s, mark %d passed over: he goes to point %d" % [x[2], "put there" if x[0] else "from where he stands", x[1], a.to])
		return
	_say(false, "nobody was there to walk")


## Follows one of them. false = he does not walk here at that time.
func _walk(one: PortPeople.One, piece: int, begins: int, id: String) -> bool:
	if not FileAccess.file_exists(f.data.path_join("rooms/%s/walk.json" % id)):
		return false
	_at(id, begins)
	if one.piece != piece or not one.actor or one.kind != 4:
		return false
	var helped := false                                  # he went through everybody for a while, as if he were stuck
	for i in MOST:
		f._physics_process(1.0 / 60)
		if i % 60 == 0:
			await process_frame
		if f.room.id != id or one.piece != piece or not one.actor or f.state.flags[0]:
			return false
		helped = helped or one.actor.stuck >= PortActor.HELPED
		if one.actor.route and one.actor.to >= 0 and one.actor.percent() >= 50:
			var way := one.actor.percent()
			var by_clock := 100.0 * (one.clock - one.begins) / (one.ends - one.begins)
			var should: float = one.stretch[0] + way / 100 * (one.stretch[1] - one.stretch[0])
			_say(one.stretch[0] > 0 and absf(by_clock - should) < 8 and not (one.hurries and f.state.second() - one.clock < 60), "person %d, script %d in room %s, %.0f percent of his way: his clock %.1f of %.1f percent, stretch %s, pace %.2f" % [one.id, piece, id, way, by_clock, should, one.stretch, one.actor.hurry])
			_helped += int(helped)
			return true
	return false


## Who is on the last piece of a way out of the room when Jack goes after him: he has come in already and is on his way there, not at the door, also when his part of the day
## would end on the dot (Person_KeepTime 0038a770, state 1; Plan_NextPart 0038a160; point 448).
func _follows() -> void:
	var seen := [0, 0]                                   # those whose part had time left, those whose part ends on the dot
	for hour in range(6, 21):
		_at("a9", hour * PortState.HOUR)
		var some := []
		for one: PortPeople.One in f.people.ones.values():
			if one.id != PortDays.EVENT and one.kind == 4 and one.piece and one.begins > 0 and one.ends > one.begins:
				some.append([one, one.piece, one.begins, "%x" % one.room])
		for x: Array in some:
			var exact := int((x[0] as PortPeople.One).exact)
			if seen[exact] == 3 or not FileAccess.file_exists(f.data.path_join("rooms/%s/walk.json" % x[3])):
				continue
			var next := await _goes(x[0], x[1], x[2], x[3], "a9")
			if not next or next == x[3] or not FileAccess.file_exists(f.data.path_join("rooms/%s/walk.json" % next)):
				continue
			var one: PortPeople.One = x[0]
			if one.kind != 4 or not _marks(one, one.piece).any(func(m: float) -> bool: return m > 0 and m < 1):
				continue                                 # there he does not come through a door
			if not await _goes(one, x[1], x[2], x[3], next) or not one.actor:
				continue
			seen[exact] += 1
			var done := PortPeople.part_done(one)
			for i in 5:
				f._physics_process(1.0 / 60)
			_say(done >= 1 and done < 2 and one.stretch[0] > 0 and one.actor.route and one.actor.to != 0, "person %d leaves room %s for %s%s: %.1f percent of his next part are over, he goes to point %d of his way" % [one.id, x[3], next, ", on the dot" if exact else "", done, one.actor.to])
	_say(seen[0] > 0 and seen[1] > 0, "%d and %d people were followed into the next room" % seen)


## Lets him walk to the last piece of his way out of a room, then Jack leaves for another one. The room he is in afterwards, "" = he does not leave there.
func _goes(one: PortPeople.One, piece: int, begins: int, id: String, to: String) -> String:
	_at(id, begins)
	if one.piece != piece or not one.actor or one.kind != 4:
		return ""
	for i in 600:                                        # until his way has begun
		f._physics_process(1.0 / 60)
		if one.piece != piece or not one.actor or f.room.id != id or f.state.flags[0]:
			return ""
		if one.actor.route and one.actor.to > 0:
			break
	await process_frame
	if not one.actor.route or one.actor.to < 1:
		return ""
	var last := one.actor.route.size() - 1
	if one.actor.route[last][4] != 2:
		return ""
	one.actor.to = last
	f.enter(to, 1)
	return "%x" % one.room


## A way behind a mark in the middle begins as far on as the part has gone since that mark.
func _begins() -> void:
	var one: PortPeople.One = f.people.ones[CONRAD]
	one.number = 1
	for piece: int in [19, 22]:
		var m := _marks(one, piece)
		one.piece = piece
		one.kind = 4
		one.begins = 36000
		one.ends = 72000
		for k in m.size():
			if m[k] >= 100:
				continue
			var end: float = m[k + 1] if k + 1 < m.size() else 100.0
			one.clock = 36000 + int((m[k] + (end - m[k]) / 4) * 360)
			f.people.scripts.runs.append(PortScripts.open(f.people.words_of(4, piece, CONRAD), 4, piece, CONRAD))
			f.people._set_stretch(one, f.people.part_done(one))
			f.people.scripts.runs.clear()
			_say(absf(f.people.stretch_done(one) - 25) < 1, "Conrad, script %d, a quarter of the way from mark %.1f to %.1f: begins at %.1f percent" % [piece, m[k], end, f.people.stretch_done(one)])


## Whoever passes a mark has exactly that share behind him, also where the part cannot be divided evenly: doors ask for 99 (Plan_Percent).
func _whole() -> void:
	var one: PortPeople.One = f.people.ones[CONRAD]
	one.begins = 36000
	var short := 0
	for long: int in [10800, 36007, 108001]:
		one.ends = one.begins + long
		for share in range(0, 10001, 100):
			f.people.has_done(CONRAD, share)
			short += int(f.people.value(CONRAD, 0x21) != share / 100)
	_say(short == 0, "after a mark %d of 303 shares are another than the mark" % short)
