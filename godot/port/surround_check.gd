extends SceneTree
## Run with --write-movie and editor/movie_writer/speaker_mode 0, 2 or 3 in a test project.
## Use synthetic tones only. No player settings or saved games are modified.
var failed := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		push_error(what)


var sound := PortSound.new()
var point := Vector3.ZERO

func where() -> Vector3:
	return point

func _initialize() -> void:
	await process_frame
	var layout := AudioServer.get_speaker_mode()
	print("LAYOUT ", layout, " buses ", [1,2,3,4][layout])
	PortSettings.kept_in = "user://surround_check_%d.json" % OS.get_process_id()
	PortSettings.apply()
	root.add_child(sound)
	var data := OS.get_environment("TEST_DATA")
	if data.is_empty():
		data = ProjectSettings.globalize_path("res://../data")
	sound.open(data, Mods.new("", false))
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = 48000
	tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
	tone.loop_end = 480
	var wave := PackedByteArray()
	wave.resize(960)
	for i in 480:
		wave.encode_s16(i * 2, int(4096 * sin(TAU * i / 48.0)))
	tone.data = wave
	var v := PortSound.Voice.new()
	v.gain = 1
	v.rounds = INF
	v.bus = sound._buses.pop_back()
	v.place = where
	v.maker = get_instance_id()
	v.player = sound._new_player(true)
	v.player.stream = tone
	v.player.bus = AudioServer.get_bus_name(v.bus)
	sound._attach(v)
	sound.voices.append(v)
	v.player.play()
	for kind: int in [1,0,3,4,5,0]:
		PortSettings.change("output", kind)
		PortSettings._known = false
		PortSettings.now.output = -1
		PortSettings.apply()
		check(PortSettings.now.output == kind, "Output did not survive reload")
		var actual: int = kind if kind < 4 else [0, 0, 4, 5][layout]
		check(PortSound.output == actual, "Wrong device fallback")
		check(AudioServer.get_bus_effect_count(0) == 1, "Duplicate master effect")
		for angle: int in [0,45,90,135,180,-135,-90,-45]:
			point = Vector3(500*sin(deg_to_rad(angle)), 0, 500+500*cos(deg_to_rad(angle)))
			for i in 12:
				sound.step(0)
				await process_frame
			var levels := []
			for channel in [1,2,3,4][layout]:
				levels.append(roundi(AudioServer.get_bus_peak_volume_left_db(0,channel)))
				levels.append(roundi(AudioServer.get_bus_peak_volume_right_db(0,channel)))
			print("PEAK ",kind," ",PortSound.output," ",angle," ",levels)
			check(v.player.playing, "Playback stopped during a mode change")
			var label := "output %d, angle %d: %s" % [kind, angle, levels]
			if actual < 4:
				check(maxi(levels[0],levels[1]) > -40, label)
				for i in range(2, levels.size()):
					check(levels[i] < -75, label)
				if actual == 1:
					check(absf(levels[0]-levels[1]) <= 1, label)
				elif absi(angle) == 45:
					check((levels[1]-levels[0])*signi(angle) > 10, label)
			else:
				var speaker: int = {0:2, 45:1, -45:0, 90:7 if actual==5 else 5, -90:6 if actual==5 else 4, 135:5, -135:4, 180:4}[angle]
				check(levels[3] > -45 and levels[speaker] > -40, label)
				for i in levels.size():
					if i != 3:
						check(levels[speaker] >= levels[i]-1, label)
		v.gain = 0
		for i in 20:
			sound.step(0)
			await process_frame
		for channel in [1,2,3,4][layout]:
			check(maxf(AudioServer.get_bus_peak_volume_left_db(0,channel), AudioServer.get_bus_peak_volume_right_db(0,channel)) < -65, "Mute failed on pair %d in mode %d" % [channel,kind])
		v.gain = 1
	sound._let_go(v)
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PortSettings.kept_in))
	print("surround_check: ", failed, " WRONG")
	quit(1 if failed else 0)
