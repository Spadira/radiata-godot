extends SceneTree
## Watches films in the running game, from before their first picture until five seconds after their last:
## --write-movie OUT.avi --fixed-fps 30 -s port/movie_shots.gd -- OUT_PREFIX SCENE:SCRIPT [PRESS]        or title instead of SCENE:SCRIPT, for the film of the title, or new, for that of a new game
## The scene is run through unseen until its film begins; then all goes at its own pace, and OUT.avi holds picture and sound of it. At second PRESS cross is held for a moment.
## Leaves a picture for every ten seconds and prints what else is heard under the film, how far picture and time are apart, whether the press ended it, and what comes afterwards.

const AFTER := 300                 # rounds that are watched after the film

var _show: PortSceneShow           # shows the film of a scene
var _stage: PortTitleStage         # or the title does
var _sound: PortSound              # of the one or the other


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Is a film on?
func _on() -> bool:
	if not is_instance_valid(_sound):                    # a press chose something behind the film
		print("WRONG  the title is gone")
		OS.kill(OS.get_process_id())
	return _stage._film != null if _stage else _show.film > 0


## Second of the film that is seen and heard.
func _second() -> float:
	var p: VideoStreamPlayer = _stage._film if _stage else _show._player
	return p.stream_position if p else -1.0


## Everything that sounds besides the film.
func _heard() -> String:
	return "music %d, voices %d" % [_sound.playing, _sound.voices.size()]


## Runs to the film, through it, and a little further.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new(data.path_join("../mods"), false)
	var field: PortField
	if args[1] == "title":
		_stage = PortTitle.open(root, data, mods).stage
		_sound = _stage.sound
	else:
		field = PortField.new()
		root.add_child(field)
		field.set_physics_process(false)
		field.start(data, mods, "a3", 1)
		_show = field.people.show
		_sound = field.people.sound
		if args[1] == "new":
			field.new_game()
		else:
			field.people.play_scene(int(args[1].get_slice(":", 0)), int(args[1].get_slice(":", 1)))
	var i := 0
	while not _on() and i < 40000:
		i += 1
		if field:
			if i % 20 == 0:                              # turns the pages
				field._talk = true
			field._physics_process(1 / 60.0)
			if i % 60 == 0:
				await process_frame
		else:
			await physics_frame
	if not _on():
		print("NO FILM after %d rounds" % i)
		OS.kill(OS.get_process_id())
	print("film %s begins after %d rounds, frame %d of OUT; %s" % ["of the title" if _stage else str(_show.film), i, Engine.get_process_frames(), _heard()])
	if field:
		field.set_physics_process(true)
	var press := float(args[2]) if args.size() > 2 else -1.0
	var was := ""
	var rounds := 0
	while _on() and rounds < 20000:
		if rounds == int(press * 60) or rounds == int(press * 60) + 12:
			_cross(rounds == int(press * 60))
		await physics_frame
		rounds += 1
		if _heard() != was:
			was = _heard()
			print("%.2f s: %s" % [rounds / 60.0, was])
		if rounds == 30 or rounds % 600 == 0:
			print("%.2f s: the film is at %.2f" % [rounds / 60.0, _second()])
			await _picture("%s_%03d.png" % [args[0], rounds / 60])
	print("over after %.2f s, frame %d of OUT; %s" % [rounds / 60.0, Engine.get_process_frames(), _heard()])
	for k in AFTER:
		await physics_frame
		if _heard() != was:
			was = _heard()
			print("  %.2f s later: %s" % [k / 60.0, was])
	await _picture(args[0] + "_after.png")
	if _stage:
		print("afterwards: the title again, its menu %s" % ("there" if _stage.there() else "not there yet"))
	if field:
		print("afterwards: room %x, film %d, scripts %s" % [field.people.room, _show.film, field.people.scripts.runs.map(func(r: PortScripts.Run) -> Array: return [r.kind, r.pc])])
	OS.kill(OS.get_process_id())


## Cross goes down or up.
func _cross(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = PortPad.KEYS.cross[0]
	e.physical_keycode = e.keycode
	e.pressed = down
	Input.parse_input_event(e)


## What is seen now.
func _picture(file: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(file)
