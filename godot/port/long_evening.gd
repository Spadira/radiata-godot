extends "res://port/hours.gd"
## A long evening at the speed of play: the restless wanderer of hours.gd before a window that is drawn, with the time of every picture and, once a minute, how much there is of everything.
## What stands still, and does anything grow?   --rendering-driver opengl3 --position 4000,4000 --resolution 640x480 -s port/long_evening.gd -- HOURS SEED FOLDER [one] [say]      never with --fixed-fps
## HOURS: 0.5 is half an hour. one: a single game that goes on, instead of a new one every two and a half minutes. FOLDER gets the files of hours.gd, minutes.csv, pictures.csv (every picture) and slow.txt.
## "Ours" is what the game itself works out: rounds, what the presses set going (with the little the tester thinks), poses, and what is freed or put off to the end of a picture. The wait for the graphics card is not in it.

const LATE := 33.0                 # ms from one picture to the next: told in slow.txt
const OURS := 12.0                 # ms of our own work in one: told as well
const MINUTE := 60000000           # microseconds
const PAGES := [PortGoods.BUY, PortGoods.SELL]      # of the shop he opens now and then
const Stutter := preload("res://port/stutter_check.gd")

var _pictures_of := PackedStringArray()      # lines of pictures.csv that are not written yet
var _lates := PackedStringArray()  # and of slow.txt
var _last_node := Stutter.Last.new()
var _first_node := Stutter.First.new()
var _began := 0                    # of this picture, microseconds
var _pre := 0                      # when its drawing began
var _post := 0                     # and was over
var _rounds_from := 0              # when its first round began, 0 = it has had none
var _many := 0                     # rounds in it
var _handing := 0.0                # ms in which threads handed over what they had made
var _skips := 0                    # pictures that do not count: the tester was writing
var _had: Array = []               # what there was in the picture before
var _was_what := ""                # and what went on
var _started := 0                  # when all began
var _next_minute := 0
var _bytes := [0.0]                # MB of the process, asked by another thread
var _asks := -1                    # its task
var _whom: Array[int] = []         # creatures there are figures of
var _count := {pictures = 0, late = 0, ours = 0}


## Nothing is to be heard, from the first sound on.
func _init() -> void:
	AudioServer.set_bus_mute(0, true)


## As hours.gd, with the clocks at work.
func _go() -> void:
	await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	PortVeil.tried = true
	PortFightZoom.wanted = true                          # the title it goes through knows it for a test and takes back that somebody plays
	if "one" in OS.get_cmdline_user_args():
		part_long = 1 << 40
	root.add_child(_last_node)
	root.add_child(_first_node)
	physics_frame.connect(_hands_over)
	RenderingServer.frame_pre_draw.connect(func() -> void: _pre = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void: _post = Time.get_ticks_usec())
	_started = Time.get_ticks_usec()
	_next_minute = _started + MINUTE
	process_frame.connect(_picture)
	await super()


## The first picture of a part: by now the files of the evening have their folder.
func _game() -> void:
	if not _part:
		process_frame.disconnect(watch._look)               # done in _picture, outside the time that counts
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/creatures.json")))
		for k: String in all:
			if int(k) > 1000 and PortPeople.figure_of(data, int(k), 1):
				_whom.append(int(k))
		_write("minutes", "minute,process MB,Godot MB,video MB,pictures MB,corners MB,nodes,orphans,objects,resources,free MB,pictures drawn,late,much of our own,fights,rooms", true)
		_write("pictures", "ms since the beginning,ms,ours,rounds,handing over,presses,poses,freeing,drawing,waiting,how many rounds", true)
		FileAccess.open(_into.path_join("slow.txt"), FileAccess.WRITE).store_line("")
	await super()


## Once for each round, before the others: what other threads have made is handed over now, so that it counts for nobody else.
func _hands_over() -> void:
	var from := Time.get_ticks_usec()
	if not _rounds_from:
		_rounds_from = from
	RenderingServer.force_sync()
	_first_node.from = Time.get_ticks_usec()
	_handing += (_first_node.from - from) / 1000.0
	_many += 1


## Creatures of every kind, in the room where he stands or in that of all fights.
func _gives_fight(f: PortField) -> void:
	var days := f.people.days
	days.back = f.people.room
	days.fight = {room = [0x142, 0x16c, 0x10c][dice.randi() % 3], by = -1, makes_room = false, against = [], music = 0, surprise = _chance(20), order = []}
	for i in dice.randi_range(1, 4):
		days.against(_whom[dice.randi() % _whom.size()], i, PackedInt64Array([160 + i, 20, 1]))
	days.fighting = true


## Now and then a shop.
func _deed(f: PortField) -> void:
	if _chance(20):
		counts.fights = counts.get("fights", 0) + 1
		_gives_fight(f)
		await p.round_(60)
		return
	if _chance(25):
		counts.shops = counts.get("shops", 0) + 1
		f._show_page(PortShopPage.open(f, PAGES[dice.randi() % PAGES.size()], 200, 1, 0))
		await p.round_(20)
		return
	await super(f)


## What goes on, in a few words.
func _what() -> String:
	var f := p.field() if p else null
	var on := p.page() if p else null
	if on:
		return "page " + (on.get_script() as Script).resource_path.get_file().get_basename()
	if not f or not f.room or not f.people:
		return "nothing"
	if f.fight:
		return "result" if f.showing else "film" if f.fight.blast else "zoom" if is_instance_valid(f.zoom) else "fight"
	if f.people.scripts.running(1, -1):
		return "scene %s" % f.people.scene
	return "talk" if f.people.message.up else "door" if f._busy else "room"


## Once a picture: how long the last one took and where.
func _picture() -> void:
	var now := Time.get_ticks_usec()
	var what := _what()
	var f := p.field() if p else null
	var have := [PortMoves._read.size(), PortStock._bodies.size(), f.people.sound._streams.size() if f and f.people else 0, PortKnown._all.size(),
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1024), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1024)]
	if _began and not _skips and _into:
		var rounds := (now - _rounds_from) / 1000.0 - _handing - _first_node.took if _rounds_from else 0.0
		var poses := (_last_node.at - _began) / 1000.0
		var freeing := maxf(_pre - _last_node.at, 0) / 1000.0
		var ms := (now - _began) / 1000.0
		var ours := rounds + _first_node.took + poses + freeing
		var line := [(now - _started) / 1000, "%.1f" % ms, "%.1f" % ours, "%.1f" % rounds, "%.1f" % _handing, "%.1f" % _first_node.took, "%.1f" % poses, "%.1f" % freeing,
				"%.1f" % (maxf(_post - _pre, 0) / 1000.0), "%.1f" % (((_rounds_from if _rounds_from else now) - _post) / 1000.0), _many]
		_pictures_of.append(",".join(line.map(func(x: Variant) -> String: return str(x))))
		_count.pictures += 1
		_count.late += int(ms > LATE)
		_count.ours += int(ours > OURS)
		if ms > LATE or ours > OURS:
			var news := PackedStringArray()
			for i in have.size():
				if _had and have[i] != _had[i]:
					news.append("%s %+d" % [["movements", "figures", "noises", "tables", "nodes", "pictures KB", "meshes KB"][i], have[i] - _had[i]])
			_lates.append("%s | %s -> %s | room %s | %s" % [_pictures_of[-1], _was_what, what, f.room.id if f and f.room else "-", ", ".join(news)])
	_skips = maxi(_skips - 1, 0)
	if watch and _into:
		watch._look()
	if now >= _next_minute and _into and _part + _count.pictures:
		_next_minute += MINUTE
		_minute(now)
	_had = have
	_was_what = what
	_rounds_from = 0
	_many = 0
	_handing = 0.0
	_first_node.took = 0.0
	_began = Time.get_ticks_usec()


## One line for this minute, and all that has waited to be written.
func _minute(now: int) -> void:
	_skips = 3
	var of := func(k: Performance.Monitor) -> float: return Performance.get_monitor(k)
	var mb := 1048576.0
	_write("minutes", "%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%d,%d,%d,%d,%.0f,%d,%d,%d,%d,%d" % [(now - _started) / float(MINUTE), _bytes[0], OS.get_static_memory_usage() / mb, of.call(Performance.RENDER_VIDEO_MEM_USED) / mb,
			of.call(Performance.RENDER_TEXTURE_MEM_USED) / mb, of.call(Performance.RENDER_BUFFER_MEM_USED) / mb, of.call(Performance.OBJECT_NODE_COUNT), of.call(Performance.OBJECT_ORPHAN_NODE_COUNT),
			of.call(Performance.OBJECT_COUNT), of.call(Performance.OBJECT_RESOURCE_COUNT), OS.get_memory_info().free / mb, _count.pictures, _count.late, _count.ours, seen.fights, seen.rooms.size()])
	for one: Array in [["pictures.csv", _pictures_of], ["slow.txt", _lates]]:
		var file := FileAccess.open(_into.path_join(one[0]), FileAccess.READ_WRITE)
		file.seek_end()
		if one[1]:
			file.store_line("\n".join(one[1]))
		file.close()
	_pictures_of.clear()
	_lates.clear()
	if _asks >= 0:
		WorkerThreadPool.wait_for_task_completion(_asks)
	var into := _bytes                                      # the number stands in the next minute's line
	_asks = WorkerThreadPool.add_task(func() -> void:
		var said := []
		OS.execute("powershell", ["-NoProfile", "-Command", "(Get-Process -Id %d).PrivateMemorySize64" % OS.get_process_id()], said)
		into[0] = int(str(said[0])) / 1048576.0 if said else 0.0)


## The tester writes: the next pictures do not count.
func _line(name: String) -> void:
	super(name)
	_skips = 3


## The same.
func _stores() -> void:
	super()
	_skips = 3
