extends SceneTree
## Does a film run evenly? Plays the beginning of each and takes the time of every picture of the game in which it is read and decoded. A film whose sound lies in pages of a whole second
## (ffmpeg's habit) makes Godot take a second of the film from the disc in one picture, once a second; a film that comes from the disc for the first time is late then (film_ahead.gd).
##   --headless -s port/film_pace_check.gd -- [plain] [FILE ...]      plain: not read ahead. A word counts for what stands behind it. Without files: all of data/films. Without --fixed-fps.
## With a window and the driver of the sound it is as in the game: --audio-driver WASAPI --rendering-driver opengl3 --position 4000,4000

const PLAYS := 12.0                # seconds of each
const LATE := 8.0                  # ms: half a picture
const FEW := 3                     # so many may be late for reasons of the computer
const ORDERS := 300                # films ordered, begun and dropped one right after the other
const Stutter := preload("res://port/stutter_check.gd")


## Films ordered and dropped without rest, as somebody does who skips one after the other, and the thread stopped now and then: no order may hold up the main thread, the list stays short, and what
## is wanted at last is read whole. How many of these went wrong.
func _orders(files: Array) -> int:
	if not files:
		return 0
	var longest := 0.0
	var many := 0                                       # the most that waited at once
	var late := 0
	for i in ORDERS:
		var from := Time.get_ticks_usec()
		PortFilmAhead._put(files[i % files.size()], i % 2 == 0)
		if i % 5 == 0:
			PortFilmAhead.drop(files[(i / 5) % files.size()])
		var took := (Time.get_ticks_usec() - from) / 1000.0
		longest = maxf(longest, took)
		late += int(took > LATE)
		many = maxi(many, PortFilmAhead._wanted.size())
		if i % 50 == 49:
			PortFilmAhead.stop()
		OS.delay_msec(i % 4)
	PortFilmAhead.stop()
	PortFilmAhead._read_at.clear()
	var small: String = files[0]
	for f: String in files:
		if FileAccess.open(f, FileAccess.READ).get_length() < FileAccess.open(small, FileAccess.READ).get_length():
			small = f
	PortFilmAhead._put("no such film.ogv", true)
	PortFilmAhead._put(small, false)
	var until := Time.get_ticks_msec() + 30000
	while PortFilmAhead._works and Time.get_ticks_msec() < until:
		OS.delay_msec(5)
	var good := late <= FEW and many <= PortFilmAhead.MOST and PortFilmAhead._read_at.keys() == [small] and not PortFilmAhead._wanted
	PortFilmAhead._read_at.clear()                      # the films below are ordered anew
	print("%s  %d orders: longest %.1f ms, over %d ms: %d, at most %d waiting; then read whole: %s" % ["ok   " if good else "WRONG", ORDERS, longest, LATE, late, many, small.get_file()])
	return int(not good)


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One film after the other.
func _go() -> void:
	Engine.max_fps = 60
	AudioServer.set_bus_mute(0, true)
	var files := OS.get_cmdline_user_args()
	if not files:
		var folder := ProjectSettings.globalize_path("res://").path_join("../data/films").simplify_path()
		for f in DirAccess.get_files_at(folder):
			if f.get_extension() == "ogv":
				files.append(folder.path_join(f))
	var last := Stutter.Last.new()
	root.add_child(last)
	var wrong := 0
	await process_frame                                     # nothing is in the tree before
	wrong += _orders(Array(files).filter(func(f: String) -> bool: return f.get_extension() == "ogv"))
	var ahead := true
	for f in files:
		if f in ["plain", "ahead"]:
			ahead = f == "ahead"
			continue
		if ahead:
			PortFilmAhead.order(f, true)
		var player := VideoStreamPlayer.new()
		var stream := VideoStreamTheora.new()
		stream.file = f
		player.stream = stream
		player.volume_db = -80
		root.add_child(player)
		player.play()
		await process_frame
		var all := PackedFloat32Array()
		var until := Time.get_ticks_msec() + int(PLAYS * 1000)
		while Time.get_ticks_msec() < until and player.is_playing():
			var from := Time.get_ticks_usec()               # the players are read after this, and `last` comes behind them
			await process_frame
			all.append((last.at - from) / 1000.0)
		all = all.slice(30)                                 # it begins
		var when := PackedStringArray()                     # which of the pictures were late, and by how much
		for i in all.size():
			if all[i] > LATE:
				when.append("%d: %.1f" % [i, all[i]])
		var late := when.size()
		all.sort()
		all.append(all[-1] if all else 0.0)                 # a film that does not open has none
		var good := all.size() > 60 and late <= FEW
		wrong += int(not good)
		print("%s  %s, %s: %d pictures, middle %.1f ms, longest %.1f, over %d ms: %d %s" % ["ok   " if good else "WRONG", f.get_file(), "read ahead" if ahead else "plain", all.size(), all[all.size() / 2], all[-1], LATE, late, ", ".join(when).left(120)])
		player.queue_free()
		await process_frame
	print("film_pace_check: %d WRONG" % wrong)
	PortFilmAhead.stop()
	OS.kill(OS.get_process_id())
