extends SceneTree
## Does a film run evenly? Plays the beginning of each and takes the time of every picture of the game in which it is read and decoded. A film whose sound lies in pages of a whole second
## (ffmpeg's habit) makes Godot take a second of the film from the disc in one picture, once a second; a film that comes from the disc for the first time is late then (film_ahead.gd).
##   --headless -s port/film_pace_check.gd -- [plain] [FILE ...]      plain: not read ahead. A word counts for what stands behind it. Without files: all of data/films. Without --fixed-fps.
## And is it shown to its end? As a scene plays it, the last picture seen and the last sound heard are compared with those of the disc:
##   ... -- ends [turbo] [slow] [N ...]      turbo and slow (12 pictures a second) count for the numbers behind them, usual takes both back. Without numbers film 3 with turbo; the plain call does that one too.
## With a window and the driver of the sound it is as in the game: --audio-driver WASAPI --rendering-driver opengl3 --position 4000,4000

const PLAYS := 12.0                # seconds of each
const LATE := 8.0                  # ms: half a picture
const FEW := 3                     # so many may be late for reasons of the computer
const ORDERS := 300                # films ordered, begun and dropped one right after the other
const ON_DISC := {1: [1219, 0.302, 39.097], 2: [530, 0.3, 16.92], 3: [464, 0.03, 14.673], 4: [935, 0.025, 29.497], 5: [151, 0.0, 4.437], 6: [1950, 0.97, 64.431], 7: [3851, 4.015, 127.528],
		8: [7704, 0.48, 252.966], 9: [7704, 0.48, 252.966]}      # film -> [its pictures, second of the first and of the last sound louder than LOUD], counted in the files of the disc
const LOUD := 0.01                 # of the loudest there can be
const SHORT := 0.1                 # seconds the sound may miss
const SLOW := 12                   # pictures a second of a computer that has too much to do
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


## Listens to the bus of the films, and looks at the picture that is shown.
class Ear:
	extends Node
	var show: PortSceneShow            # plays the film
	var catch := AudioEffectCapture.new()
	var heard := 0                     # samples so far
	var first := -1                    # sample of the first loud one
	var last := -1                     # and of the last
	var picture := 0                   # of the film, the last one that was seen
	var bare := 0                      # pictures of the game in which the film was on and its pane drew nothing, after its beginning

	## The rounds of the scene.
	func _physics_process(_delta: float) -> void:
		show.step()

	## What has come since the picture before.
	func _process(_delta: float) -> void:
		var new := catch.get_buffer(catch.get_frames_available())
		for i in new.size():
			if maxf(absf(new[i].x), absf(new[i].y)) > LOUD:
				first = heard + i if first < 0 else first
				last = heard + i
		heard += new.size()
		if show._player and show._player.stream_position > 0:
			picture = maxi(picture, ceili(show._player.stream_position * PortSceneShow.PICTURES))
		elif show._player and picture and not (show._screen as PortFilmPane).shows():
			bare += 1


## Film n as a scene plays it, to its end. 1 = its end was cut off.
func _end_of(n: int, turbo: bool, slow: bool) -> int:
	var ear := Ear.new()
	ear.show = PortSceneShow.open(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", false))
	var bus := maxi(AudioServer.get_bus_index(PortSettings.bus("music")), 0)
	ear.catch.buffer_length = 1.0
	AudioServer.add_bus_effect(bus, ear.catch)
	PortTurbo.turn(turbo)
	Engine.max_fps = SLOW if slow else 60
	root.add_child(ear.show)
	root.add_child(ear)
	ear.show.command(0x7c, 0, PackedInt64Array([n, 0, 9]))
	var from := Time.get_ticks_msec()
	while ear.show.film:
		await process_frame
	var took := (Time.get_ticks_msec() - from) / 1000.0
	for i in 5:                                          # what the driver still has
		await process_frame
	PortTurbo.turn(false)
	Engine.max_fps = 60
	var of: Array = ON_DISC[n]
	var sounds: float = (ear.last - ear.first) / AudioServer.get_mix_rate()
	var good: bool = ear.picture >= of[0] - (3 if slow else 1) and sounds > of[2] - of[1] - SHORT and ear.bare == 0
	print("%s  end of film %d%s%s: picture %d of %d; %.2f s from the first loud sound to the last, on the disc %.2f; without a picture: %d; it took %.1f s" % ["ok   " if good else "WRONG", n, " with turbo" if turbo else "", " on a slow computer" if slow else "", ear.picture, of[0], sounds, of[2] - of[1], ear.bare, took])
	ear.queue_free()
	ear.show.queue_free()
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	await process_frame
	return int(not good)


## The ends that are asked for, one after the other. How many were cut off.
func _ends(asked: Array) -> int:
	PortPad.begin()                                      # a controller that plays in another window ends no film here; film 6 stops for buttons
	var wrong := 0
	var turbo := false
	var slow := false
	var any := false
	for a: String in asked:
		match a:
			"turbo": turbo = true
			"slow": slow = true
			"usual":
				turbo = false
				slow = false
			_ when a.is_valid_int():
				any = true
				wrong += await _end_of(int(a), turbo, slow)
	return wrong if any else await _end_of(3, true, slow)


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
	if "ends" in files:
		await process_frame
		print("film_pace_check: %d WRONG" % await _ends(files))
		PortFilmAhead.stop()
		OS.kill(OS.get_process_id())
		return
	var last := Stutter.Last.new()
	root.add_child(last)
	var wrong := 0
	await process_frame                                     # nothing is in the tree before
	wrong += _orders(Array(files).filter(func(f: String) -> bool: return f.get_extension() == "ogv"))
	if DisplayServer.get_name() != "headless":            # there only the time of the rounds runs
		wrong += await _ends([])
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
