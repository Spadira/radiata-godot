extends SceneTree
## Records what the port would send to the loudspeakers:  godot -s port/sound_record.gd -- FOLDER fight|loop SECONDS
## fight: three wolves in room 45, into music.wav, noises.wav, voices.wav and master.wav. loop: the ends of five pieces of music, one after the other, into loop6.wav and so on.
## It runs as fast as the clock, because the sound does.

var _to := ""  # folder of the recordings


## Records what is asked for, then ends.
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	_to = a[0]
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	if a[1] == "loop":
		await _loops(data, float(a[2]))
	else:
		await _fight(data, int(a[2]))
	OS.kill(OS.get_process_id())


## A recorder at the end of a bus.
func _recorder(of: String) -> AudioEffectRecord:
	var r := AudioEffectRecord.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index(of), r)
	r.set_recording_active(true)
	return r


## The last seconds of five pieces and what comes after they went back.
func _loops(data: String, seconds: float) -> void:
	var files: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("sound/sound.json")))["music"]
	for n in [6, 16, 29, 45, 54]:
		var known: Array = files[str(n)]
		var p := AudioStreamPlayer.new()
		root.add_child(p)
		p.stream = AudioStreamOggVorbis.load_from_file(data.path_join("sound/music/%d.ogg" % n))
		p.stream.loop = true
		p.stream.loop_offset = known[1]
		var r := _recorder("Master")
		p.play(maxf(known[0] - seconds / 2, 0))
		await create_timer(seconds).timeout
		r.get_recording().save_to_wav(_to.path_join("loop%d.wav" % n))
		AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
		p.queue_free()
		print("piece %d: %.3f s long, back to %.3f" % [n, known[0], known[1]])


## A fight with calls, each kind of sound by itself.
func _fight(data: String, seconds: int) -> void:
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	for who in [2, 3]:
		field.state.party.append([who, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x45, by = -1, makes_room = false, against = [], music = 29, surprise = false, order = []}
	for i in 3:
		field.people.days.against(1023, i, PackedInt64Array([160 + i, 20, 1]))
	field.people.days.fighting = true
	while not field.fight:
		await physics_frame
	var all := {}
	for of: String in ["Master", PortSettings.bus("music"), PortSettings.bus("noises"), PortSettings.bus("voices")]:
		all[of] = _recorder(of)
	var full := {}  # fighter -> his HP at the start
	for i in seconds * 60:
		await physics_frame
		if not field.fight:
			break
		for f in field.fight.fighters:                      # it shall last
			full[f] = full.get(f, f.values.record["hp"])      # never more than at the start: with more than all of them a script knows no state for him
			f.values.record["hp"] = full[f]
	for of: String in all:
		(all[of] as AudioEffectRecord).get_recording().save_to_wav(_to.path_join(of.to_lower() + ".wav"))
	print("recorded")
