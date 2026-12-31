extends "res://port/left_check.gd"
## What the wait of sound_guard.gd costs: in a town and in a full fight, ten seconds with it and ten without, again and again.
## Only with the real driver of the sound and a window it says something:  --audio-driver WASAPI --rendering-driver opengl3 --position 4000,4000 -s port/sound_wait_check.gd [-- [times=N] [guarded | unguarded] [fights]]        guarded: always with it; unguarded: never; fights: no town

const SLOW := 20.0                 # ms: a picture that came too late at 60 a second
const TOO_LONG := 3.0              # ms a wait may take
const PART := 10.0                 # seconds

var _waits := PackedFloat64Array()  # ms of each wait
var _last := 0                     # when the last picture came, microseconds
var _pictures := {true: PackedFloat64Array(), false: PackedFloat64Array()}      # guarded or not -> ms from picture to picture
var _guarded := false              # this part is with it
var _only := []                    # [with it or not] for every part; [] = in turn
var _voices := 0                   # most noises and voices at once


## A town, then a fight.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortField.silent = true
	PortSettings.kept_in = "user://wait_settings.json"
	FileAccess.open(PortSettings.kept_in, FileAccess.WRITE).store_string('{"volume": 0}')      # nobody shall hear it
	PortMap.there(data)
	var turns := 4
	var town := true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("times="):
			turns = int(a.trim_prefix("times="))
		elif a == "guarded":
			_only = [true]
		elif a == "unguarded":
			_only = [false]
		elif a == "fights":
			town = false
	await _new_game()
	Engine.max_fps = 60
	process_frame.disconnect(PortSoundGuard.wait)
	process_frame.connect(_picture)
	print("driver %s, %s, %d ms behind, loudness of everything %.2f" % [AudioServer.get_driver_name(), AudioServer.get_output_device(), AudioServer.get_output_latency() * 1000, AudioServer.get_bus_volume_linear(0)])
	f.enter("a5", 1)
	f.state.clock = 12 * PortState.HOUR
	await _rounds(120)
	if town:
		await _part("town", turns, false)
	await _part("fight", turns, true)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## So many times with and without; in a fight something goes on all the time, and a new one begins when it is over.
func _part(where: String, turns: int, fights: bool) -> void:
	_waits.clear()
	_voices = 0
	_pictures = {true: PackedFloat64Array(), false: PackedFloat64Array()}
	for i in turns * 2:
		_last = 0
		_guarded = _only[0] if _only else i % 2 == 0
		print("%s, part %d, %s" % [where, i, "with it" if _guarded else "without"])      # known if the program ends without a word
		var end := Time.get_ticks_msec() + PART * 1000
		while Time.get_ticks_msec() < end:
			if fights and not f.fight:
				_last = 0
				await _begin()
				_last = 0
			elif fights and dice.randi() % 120 == 0:
				_starts(["links", "ailments", "film"][dice.randi() % 3])
			_voices = maxi(_voices, f.people.sound.voices.size())
			await physics_frame
	var most := _of(_waits, 1)
	wrong += int(most > TOO_LONG)
	print("%s  %s: %d waits, %.3f ms each, 99 of 100 below %.3f, highest %.3f; %d voices at most" % ["right" if most <= TOO_LONG else "WRONG", where, _waits.size(), _mean(_waits), _of(_waits, 0.99), most, _voices])
	for with: bool in _only if _only else [true, false]:
		var p: PackedFloat64Array = _pictures[with]
		print("       pictures %s: %d, %.3f ms each, 99 of 100 below %.2f, highest %.2f, %d too late" % ["with it" if with else "without", p.size(), _mean(p), _of(p, 0.99), _of(p, 1), Array(p).filter(func(ms: float) -> bool: return ms > SLOW).size()])


## A fight of three against three; it stands when this returns.
func _begin() -> void:
	var days := f.people.days
	for one: int in [1, 2, 47]:
		days.party(one, 1, false)
	days.back = f.people.room
	days.fight = {room = 0x16c, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL}
	for i in 3:
		days.against([1012, 1039, 1022][i], i, PackedInt64Array([160 + i, 0x70014 if i == 0 else 20, 0x8000001 if i == 0 else 1]))
	days.fighting = true
	for i in 600:
		if f.fight and f.fight.led and f.fight.led.actor:
			break
		await physics_frame
	await _rounds(60)


## Once a picture, where the wait has its place.
func _picture() -> void:
	var now := Time.get_ticks_usec()
	if _last:
		_pictures[_guarded].append((now - _last) / 1000.0)
	_last = now
	if _guarded:
		PortSoundGuard.wait()
		_waits.append((Time.get_ticks_usec() - now) / 1000.0)


## The middle of these.
func _mean(of: PackedFloat64Array) -> float:
	return Array(of).reduce(func(a: float, b: float) -> float: return a + b, 0.0) / maxi(of.size(), 1)


## So large a part of these is not larger; 1 = the largest.
func _of(of: PackedFloat64Array, part: float) -> float:
	var all := of.duplicate()
	all.sort()
	return all[mini(int(all.size() * part), all.size() - 1)] if all else 0.0
