extends SceneTree
## Counts the rounds that take longer than 1/60 s, in a fixed walk through three rooms and one fight:   -s port/slow_check.gd -- [walk,fight] [most=N: more than N slow rounds count as WRONG]
## The same steps each time (chance begins with the same number), so two states of the port can be laid side by side. Only worth something on a quiet computer: run it three times and take
## the lowest count. With a window (--rendering-driver opengl3) the time between two pictures is counted as well; without one only rules and poses are measured, nothing of the drawing.
## speed_check.gd measures how long single things take; this one only says how often the player would see a stutter, and where.

const LONGEST := 1000.0 / 60       # ms a round and its picture may take
const WALK := ["a5", "1f5", "a3"]  # rooms behind each other
const ROUNDS := 420                # in each of them
const FOES := [1020, 1018]         # opponents of the fight
const FIGHT := 900                 # rounds of it
const TOLD := 8                    # so many of the worst are named

var _data := ""                    # folder of the converted data
var _field: PortField              # the game
var _slow := []                    # [ms, where, round, what was new], one for each slow round
var _many := 0                     # rounds measured
var _late := 0                     # pictures that came later than 1/30 s after the one before, with a window


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Both parts, or the one asked for, and the counts.
func _go() -> void:
	var parts := PackedStringArray(["walk", "fight"])
	var most := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("most="):
			most = int(a.get_slice("=", 1))
		else:
			parts = a.split(",")
	await process_frame
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	PortFightZoom.wanted = true                          # the way into the fight as the player sees it; only with a window
	PortKnown.order_game(_data)                          # as while the title stands
	PortWarm.begin()
	while PortWarm.working:
		await process_frame
	seed(1)
	_field = PortField.new()
	_field.fights = true
	_field.state.clock = 12 * PortState.HOUR
	root.add_child(_field)
	_field.set_physics_process(false)                    # the rounds are given here, one for each picture
	_field.set_process(false)
	if not _field.start(_data, Mods.new(_data.path_join("../mods"), false), "a3", 1):
		print("WRONG: the room does not open")
	elif "walk" in parts:
		await _walk()
	if "fight" in parts:
		await _fight()
	_slow.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for s: Array in _slow.slice(0, TOLD):
		print("  %.1f ms: %s, round %d%s" % s)
	print("%d of %d rounds longer than 1/60 s%s" % [_slow.size(), _many, "" if DisplayServer.get_name() == "headless" else "; %d pictures later than 1/30 s" % _late])
	print("%d WRONG" % int(_many == 0 or most >= 0 and _slow.size() > most))
	OS.kill(OS.get_process_id())


## Through the rooms as through doors, in circles, with a kick now and then.
func _walk() -> void:
	for id: String in WALK:
		_field._through(id, 1)
		for i in ROUNDS:
			_field.hand = Vector2(0, -0.9).rotated(i / 45 * 2.1)
			_field._kick = i % 100 == 99
			await _round("on the way to %s" % id if _field.room.id != id else "room " + id, i)
	_field.hand = Vector2.INF


## One fight with two companions, blows all the time.
func _fight() -> void:
	_field.hand_out()
	_field.state.party.clear()
	_field.state.party.append_array([[2, 0], [47, 0]])
	var days := _field.people.days
	days.back = _field.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for k in FOES.size():
		days.against(FOES[k], k, PackedInt64Array([160 + k, 20, 1]))
	for i in 20:                                         # opponents are named a third of a second before
		await _round("before the fight", i)
	days.fighting = true
	for i in FIGHT:
		if _field.fight:
			_field.fight.strike = i % 20 == 0
			_field.hand = Vector2(0, -1).rotated(i / 21 * 0.7)
		await _round("fight" if _field.fight else "the fight is set up or over", i)
	if not _field.fight:
		print("  the fight was over before the last round")


## One round and its picture, with a clock.
func _round(where: String, i: int) -> void:
	var had := [PortMoves._read.size(), PortStock._bodies.size(), _field.people.sound._streams.size(), PortKnown._all.size()]
	var began := Time.get_ticks_usec()
	_field._physics_process(1 / 60.0)
	_field._process(1 / 60.0)
	var ms := (Time.get_ticks_usec() - began) / 1000.0
	_many += 1
	if ms > LONGEST:
		var news := ""
		var now := [PortMoves._read.size(), PortStock._bodies.size(), _field.people.sound._streams.size(), PortKnown._all.size()]
		for k in 4:
			if now[k] != had[k]:
				news += ", %d new %s" % [now[k] - had[k], ["sets of movements", "figures", "noises", "tables"][k]]
		_slow.append([ms, where, i, news])
	await process_frame
	_late += int(Time.get_ticks_usec() - began > 2 * LONGEST * 1000)
