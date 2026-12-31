extends SceneTree
## Noises and music at 30, 60 and 120 pictures a second, at as many as the computer gives, and in turbo:  --headless -s port/sound_rates_check.gd     (no pictures, about a minute; never with --fixed-fps: it asks the clock)
## The same half minute of a street, begun alike each time. Every noise has to be ordered in the same round, once, and to sound at the next picture; the music has to go on at its own speed whatever the game does.

const PLACE := "1f5"               # Radiata, with people who walk, and noises without end
const HOUR := 12                   # when
const ROUNDS := 900                # of the game each time
const WAYS := [[30, false], [60, false], [120, false], [0, false], [60, true]]      # pictures a second, 0 = as many as there can be; turbo

var wrong := 0  # how many tests failed
var _data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var _field: PortField  # the game of this time


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## All ways, each compared with the second, 60 pictures a second.
func _go() -> void:
	await process_frame
	var all := []
	for way: Array in WAYS:
		all.append(await _once(way[0], way[1]))
	var usual: Dictionary = all[1]
	for i in all.size():
		var got: Dictionary = all[i]
		var name := "%s pictures a second%s" % [WAYS[i][0] if WAYS[i][0] else "all", ", turbo" if WAYS[i][1] else ""]
		_say(got.orders == usual.orders and got.orders.size() > 20, "%s: %d noises, in the same rounds as with 60: %s" % [name, got.orders.size(), _apart(got.orders, usual.orders)])
		_say(got.room == PLACE, "%s: he has stayed in the room" % name)
		_say(got.late <= 0, "%s: each has begun when it was ordered; %d had not" % [name, got.late])
		_say(absf(got.went / got.beside - 1) < 0.02 and got.went > 0, "%s: %.1f s passed for %.1f s of the game, the music went on %.2f s, a piece nobody touches %.2f s" % [name, got.real, ROUNDS / 60.0, got.went, got.beside])
		_say(absf(got.counted / got.real / 60 - 1) < 0.05, "%s: the sound made %.1f rounds a second" % [name, got.counted / got.real])
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The first difference of two lists, "" = none.
func _apart(a: Array, b: Array) -> String:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return "%s, not %s" % [a[i], b[i]]
	return "" if a.size() == b.size() else "%d, not %d" % [a.size(), b.size()]


## The half minute once. orders = [round, set, number, loudness], late = noises whose player did not run at once, went, beside = seconds the music and an untouched player went on in `real` seconds, counted = rounds of the sound.
func _once(pictures: int, turbo: bool) -> Dictionary:
	seed(7)
	_field = PortField.new()
	root.add_child(_field)
	_field.people.show_figures = false
	_field.set_physics_process(false)
	_field.set_process(false)
	_field.start(_data, Mods.new("", false), PLACE, 1)
	_field.state.clock = 5 * PortState.DAY + HOUR * PortState.HOUR
	_field.people.days.new_day()
	_field.people.begin_day()
	seed(7)
	_field.enter(PLACE, 1)
	var s := _field.people.sound
	for i in 90:                                         # until the music plays
		_field._physics_process(1 / 60.0)
	Engine.max_fps = pictures
	if turbo:
		PortTurbo.turn(true)
	for i in 30:
		await process_frame
	s.noting = true
	s.notes.clear()
	var out := {orders = [], late = 0}
	var came := s._came
	var beside := AudioStreamPlayer.new()                # the measure: nobody touches it. The driver of the tests is a clock of its own that falls behind on a busy computer, for both alike
	beside.stream = s._player.stream
	root.add_child(beside)
	beside.play(s._player.get_playback_position())
	var from := s._player.get_playback_position()
	var from_beside := beside.get_playback_position()
	var since := Time.get_ticks_usec()
	for i in ROUNDS:
		await physics_frame
		_field.hand = Vector2.from_angle(i / 8.0)        # he runs in small circles: steps
		_field._left_door = false                        # no door takes him: the dark of one goes by the clock, not by rounds
		var before := s.voices.duplicate()
		_field._physics_process(1 / 60.0)
		for n: Array in s.notes:
			out.orders.append([i, n[0], n[1], n[2]])
		s.notes.clear()
		for v: PortSound.Voice in s.voices:
			out.late += int(not v in before and not v.player.playing)
	out.real = (Time.get_ticks_usec() - since) / 1000000.0
	out.went = s._player.get_playback_position() - from
	out.beside = beside.get_playback_position() - from_beside
	beside.queue_free()
	out.counted = s._came - came
	out.room = _field.room.id
	PortTurbo.turn(false)
	Engine.max_fps = 0
	_field.queue_free()
	await process_frame
	return out
