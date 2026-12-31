extends "res://port/leak_check.gd"
## Does the program stand it when a game is left at any moment, while other threads are at work? A fight begins with something going on in it (nothing, a volty film, a link, ailments), and after
## a number of rounds by chance, often before it even stands, another game begins or another room is entered. Meanwhile figures, movements and rooms are ordered that nobody asked for.
## A fault in another thread ends the program without a word: only a run that says how many times it went is a good one.
## Run: --headless --fixed-fps 60 -s port/left_check.gd [-- [seed=N] [rounds=N] [quiet] [unguarded]]        quiet: nothing is ordered besides; unguarded: without sound_guard.gd

const WAYS := ["nothing", "nothing", "film", "links", "ailments"]
const LAST := 260                  # rounds after which it is left at the latest

var goes := 200                    # how often it is left
var busy := true                   # figures and movements are ordered besides
var files := PackedStringArray()   # all figures there are
var rooms := PackedStringArray()   # all rooms there are


## Leaves one game after the other.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortField.silent = true
	PortSettings.kept_in = "user://left_settings.json"
	FileAccess.open(PortSettings.kept_in, FileAccess.WRITE).store_string('{"volume": 0}')      # nobody shall hear it, whatever driver
	PortMap.there(data)
	dice.seed = 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seed="):
			dice.seed = int(a.trim_prefix("seed="))
		elif a.begins_with("rounds="):
			goes = int(a.trim_prefix("rounds="))
		elif a == "unguarded":
			PortSoundGuard._on = true
		elif a == "quiet":
			busy = false
	files = DirAccess.get_directories_at(data.path_join("persons"))
	rooms = DirAccess.get_directories_at(data.path_join("rooms"))
	await _new_game()
	print("driver %s, loudness of everything %.2f" % [AudioServer.get_driver_name(), AudioServer.get_bus_volume_linear(0)])
	var began := Time.get_ticks_msec()
	for i in goes:
		await _once()
		if i % 10 == 9:
			print("left %d times, %.0f s, %d MB, %d nodes without a parent" % [i + 1, (Time.get_ticks_msec() - began) / 1000.0, OS.get_static_memory_usage() >> 20, Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
	print(preload("res://port/verdict.gd").line("left_check", goes, wrong, "times left"))
	OS.kill(OS.get_process_id())


## A fight begins and is left after some rounds, whatever is there by then.
func _once() -> void:
	var days := f.people.days
	for one: int in [1, 2, 47]:
		days.party(one, 1, false)
	days.back = f.people.room
	days.fight = {room = 0x16c, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL}
	for i in 3:
		days.against([1012, 1039, 1022][i], i, PackedInt64Array([160 + i, 0x70014 if i == 0 else 20, 0x8000001 if i == 0 else 1]))
	days.fighting = true
	var left := dice.randi_range(0, LAST)
	var way: String = WAYS[dice.randi() % WAYS.size()]
	var begun := false                                       # what goes on in it has begun
	for i in left:
		if busy and dice.randi() % 12 == 0:
			_order()
		if f.fight and not begun and dice.randi() % 20 == 0:
			begun = true
			_starts(way)
		if not is_instance_valid(f):
			break
		await physics_frame
	if busy:
		for i in 6:
			_order()
	if dice.randi() % 4 == 0 and is_instance_valid(f) and not f.fight:
		f.enter(["a3", "a5", "1d3", "28"][dice.randi() % 4], 1)
		await _rounds(dice.randi_range(1, 40))
	await _new_game()


## Something is ordered that nobody will ask for: a figure, movements for it, or a room.
func _order() -> void:
	var file := files[dice.randi() % files.size()]
	match dice.randi() % 5:
		0, 1:
			PortStock.order_person(data, file, mods)
		2, 3:
			PortMoves.order(data, file, [PortMoves.usual(data, file)])
		4:
			PortStock.order_room(data, rooms[dice.randi() % rooms.size()], mods)


## What goes on in the fight, begun without waiting for it.
func _starts(what: String) -> void:
	var g := f.fight
	if not g.led or not g.led.actor:
		return
	var me := g.led.actor as PortFighter
	var everybody := g.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	if everybody.has(null):
		return
	match what:
		"film":
			f.state.flags[PortVolty.LEARNED + g._sort(g.led.values.weapon)] = 1
			me.gauge = 100
			me.volty.points = 100
			me.target = everybody.filter(func(a: PortFighter) -> bool: return a.side == 1)[0]
			me.asks_blast = true
		"links":
			_link = _link % 10 + 1
			for a: PortFighter in everybody:
				if a.side == 0:
					a.gauge = 100
			g.links.begin(me, _link, everybody)
		"ailments":
			for i in everybody.size():
				(everybody[i] as PortFighter).effects._take(1 + (i + _link) % 9, PortEffects.FOREVER)
