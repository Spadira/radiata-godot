extends SceneTree
## Lists every sound of the story, for a comparison with a recording of the original:  FIGHTS=1 godot --headless -s port/sound_story.gd -- ROUNDS PRESS [MOMENTS.json FILE [SCENE]]
## A new game from its first scene, or the saved moment whose file ends with FILE (see sound_states.gd), with SCENE (501.2) begun there anew. Somebody presses the button every PRESS rounds (0 = never) and walks nowhere.
## One line each, first the round of 1/60 s: ROOM, SCENE file.script, MUSIC piece and volume, SOUND set or kind, number, loudness and why it was not heard, ENDS an endless noise that stopped.

var _field: PortField              # the game
var _round := 0


## A line with its round.
func _tell(text: String) -> void:
	print("%d %s" % [_round, text])


## Plays and lists.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	_field = PortField.new()
	root.add_child(_field)
	_field.fights = OS.has_environment("FIGHTS")
	_field.people.show_figures = false
	_field.set_physics_process(false)
	_field.set_process(false)
	_field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	var sound := _field.people.sound
	sound.noting = true
	if args.size() > 3:
		_moment(args[2], args[3])
		if args.size() > 4:
			_field.people.play_scene(args[4].get_slice(".", 0).to_int(), args[4].get_slice(".", 1).to_int())
	else:
		_field.new_game()
	var press := int(args[1])
	var again := false                                   # a scene with a way of its own for the developers (flag 1f40) only gets ready by it, and is then begun once more
	if args.size() > 4:
		again = _field.people._of_scene.get(args[4].get_slice(".", 1), {}).get("", []).has(float(0x1f40))
	var was := ["", [], []]                              # room, scenes and music of the round before
	var sounding := {}                                   # endless noises: mark, set and number -> true
	for i in int(args[0]):
		_round = i
		if press and i % press == 0:
			_field._talk = true
			_field._on = true
		_field._physics_process(1 / 60.0)
		if again and i > 1 and not _field.people.scripts.running(1, -1):
			again = false
			_tell("AGAIN")
			_field.people.play_scene(args[4].get_slice(".", 0).to_int(), args[4].get_slice(".", 1).to_int(), false)
		if _field.page:                                  # nobody is there to answer it
			_tell("PAGE %s" % _field.page.get_script().get_global_name())
			_field.page.closed.emit(null)
			_field.page.queue_free()
			_field.page = null
		if _field.room.id != was[0]:
			was[0] = _field.room.id
			_tell("ROOM %s at %s" % [was[0], _field.state.hour_text()])
		var scenes := _field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 1).map(func(r: PortScripts.Run) -> int: return r.number)
		if scenes != was[1]:
			was[1] = scenes
			_tell("SCENE %s" % [scenes])
		var now := [sound.piece if sound.playing >= 0 else 0, int(sound._now)]
		if not was[2] or now[0] != was[2][0] or (now[1] == 0) != (was[2][1] == 0):
			_tell("MUSIC %d volume %d" % now)
		was[2] = now
		for n: Array in sound.notes:
			_tell("SOUND %s %d loud %d %s" % n)
		sound.notes.clear()
		var here := {}
		for v in sound.voices:
			if v.rounds == INF and not v.fade:
				here["%x %d:%d" % [v.mark, v.slot, v.number]] = true
		for k: String in sounding:
			if not here.has(k):
				_tell("ENDS " + k)
		sounding = here
		if i % 300 == 0:
			await process_frame
	OS.kill(OS.get_process_id())


## Puts the game into a moment that was saved in the original: flags, variables, clock and room; scenes that were running are not.
func _moment(path: String, file: String) -> void:
	for m: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(path)):
		if not str(m.file).ends_with(file):
			continue
		var b := str(m.flags).hex_decode()
		for i in 8192:
			_field.state.flags[i] = b[i >> 3] >> (i & 7) & 1
		_field.state.flags[0] = 0
		_field.state.flags[0x63] = 0
		_field.state.vars = PackedInt32Array(m.vars)
		_field.state.clock = int(m.clock)
		_field.people.begin_day()
		_field.people.scripts.runs.clear()
		_field.people.scene_over()
		_field.people.sound.end_noises()
		_field.enter("%x" % int(m.room), 1)
		var here := []
		for w: Array in m.get("who", []):                # number, copy, place, which way he looks
			var one: PortPeople.One = _field.people.ones.get(int(w[0]) | int(w[1]) << 16)
			var a: PortActor = _field.jack if w[0] == 1 else one.actor if one else null
			here.append("%d.%d%s" % [w[0], w[1], "" if a else " MISSING"])
			if a:
				a.at = Vector3(w[2], w[3], w[4])
				a.heading = -atan2(w[5][0], w[5][2])
		print("WHO ", ", ".join(here), "; here: ", ", ".join(_field.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).map(func(o: PortPeople.One) -> String: return "%d.%d" % [o.id & 0xffff, o.id >> 16])))
		return
