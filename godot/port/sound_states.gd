extends SceneTree
## Puts the port into moments saved in the original and compares what sounds:  godot --headless -s port/sound_states.gd -- MOMENTS.json [rounds] [marks] [scripts]
## MOMENTS: [{room, clock, flags (hexadecimal, 1024 bytes), vars, plays, places: [[bits, piece, volume, ..] x 3], echo, now: [[set, number, mark, volume, both sides, muted, ..]]}]
## One line of JSON a moment: what plays, the piece and loudness of the room, the echo and the endless noises, first the original's, then the port's.


## Sets flags, variables and the clock of each moment, enters its room, waits and prints what sounds beside what the original played.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	var field := PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	var sound := field.people.sound
	var began := Time.get_ticks_msec()
	for m: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(args[0])):
		if Time.get_ticks_msec() - began > 100000:
			print("time over")
			break
		var id := "%x" % int(m.room)
		if not FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)):
			continue
		field.state.flags.fill(0)
		var b: PackedByteArray = str(m.flags).hex_decode()
		for i in 8192:
			field.state.flags[i] = b[i >> 3] >> (i & 7) & 1
		field.state.flags[0] = 0
		field.state.flags[0x63] = 0
		field.state.vars = PackedInt32Array(m.vars)
		field.state.clock = int(m.clock)
		field.people.begin_day()
		field.people.scripts.runs.clear()
		field.people.days.fighting = false
		field.people.days.night = 0
		field.people.scene_over()
		sound.voices.map(func(v: PortSound.Voice) -> void: v.rounds = 0)
		sound.missed.clear()
		field.enter(id, 1)
		for i in int(args[1]) if args.size() > 1 else 90:
			field._physics_process(1 / 60.0)
			if field.page:
				field.page.queue_free()
				field.page = null
		var loops := []
		for v in sound.voices:
			if v.rounds == INF and not v.fade:
				loops.append([v.slot, v.number])
		var p := sound.places[0]
		print("S ", JSON.stringify([m.file, id, int(m.clock) % PortState.DAY / 3600, [m.plays, m.places[0][1], m.places[0][2], int(m.places[0][0]) >> 17 & 1, m.echo, m.now], [sound.playing, p.number, p.loud, int(p.by_clock), sound.get("echo"), loops], sound.missed]))
		if args.has("marks"):                                # whose endless noises these are: the bits 8 to 27 of a mark say it
			print(id, " marks ", sound.voices.filter(func(v: PortSound.Voice) -> bool: return v.rounds == INF).map(func(v: PortSound.Voice) -> String: return "%d:%d %x" % [v.slot, v.number, v.mark]))
		if args.has("scripts"):
			print(id, " runs ", field.people.scripts.runs.map(func(r: PortScripts.Run) -> Array: return [r.kind, r.number, r.pc]))
	OS.kill(OS.get_process_id())
