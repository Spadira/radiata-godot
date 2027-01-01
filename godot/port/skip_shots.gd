extends SceneTree
## Pictures of the pause with its sign, and a skip by real presses:  --position 4000,4000 --resolution 1280x720 -s port/skip_shots.gd -- OUT_PREFIX SCENE:SCRIPT or new [film] [4:3] [32:9] ..
## With "film" it first runs to the film of the scene. Each shape gives one more picture of the sign. Then T, and what is seen every half second until the player has the game again. If the scene ends in a fight, the way into it is seen as well: 14 pictures of it, one every half second.

const SIZES := {"4:3": Vector2i(960, 720), "32:9": Vector2i(1600, 450)}

var _out := ""


## Begins; the rest waits for pictures.
func _initialize() -> void:
	_go()


## The way described above.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	_out = args[0]
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var field := PortField.new()
	field.fights = true
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.set_physics_process(false)
	if args[1] == "new":
		field.new_game()
	else:
		field.people.play_scene(int(args[1].get_slice(":", 0)), int(args[1].get_slice(":", 1)))
	var i := 0
	while i < (40000 if "film" in args else 400) and not ("film" in args and field.people.show.film):
		i += 1
		if i % 20 == 0:
			field._talk = field.people.message.up
		field._physics_process(1 / 60.0)
		if i % 60 == 0:
			await process_frame
	field.set_physics_process(true)
	await _wait(1.0)
	print("round %d, film %d, can be skipped: %s" % [i, field.people.show.film, field.skip.can()])
	_key(KEY_ENTER if PortPad.KEYS.start.has(KEY_ENTER) else PortPad.KEYS.start[0], true)
	await _wait(0.4)
	print("the pause: %s, it offers %s" % [field.page is PortPause, field.page is PortPause and field.page.offers_skip])
	var film_at: float = field.people.show._player.stream_position if field.people.show.film else 0.0
	await _wait(0.5)
	if field.people.show.film:
		print("the film stood still: ", is_equal_approx(film_at, field.people.show._player.stream_position))
	await _picture("keys")
	for shape: String in args.slice(2):
		if SIZES.has(shape):
			root.size = SIZES[shape]
			await _wait(0.3)
			await _picture("at_" + shape.replace(":", "_"))
	PortPad.by_pad = true
	for named: String in ["Xbox Controller", "PS4 Controller"]:
		PortControls.named = named.to_lower()
		await _wait(0.2)
		await _picture(named.get_slice(" ", 0))
	PortControls.named = ""
	PortPad.by_pad = false
	_key(KEY_T, true)
	var since := Time.get_ticks_msec()
	await process_frame
	_key(KEY_T, false)
	print("after T: ", "it is skipped" if field.skip.busy() else "NOTHING, it goes on")
	var n := 0
	while field.skip.busy() and n < 200:
		await _wait(0.5)
		n += 1
		if n in [1, 5]:
			await _picture("dark%d" % n)
	print("the player has it again after %.1f s because of %s, %d rounds, room %x, loud %.2f, 3D %s" % [(Time.get_ticks_msec() - since) / 1000.0, field.skip.why, field.skip.rounds, field.people.room,
		AudioServer.get_bus_volume_linear(0), not root.disable_3d])
	await _picture("again")
	await _wait(1.0)
	await _picture("later")
	if field.fight or field.people.days.fighting:
		print("a fight: it has begun %s, with the old picture growing %s" % [field.fight != null, is_instance_valid(field.zoom)])
		for k in 14:
			await _wait(0.5)
			await _picture("fight%02d" % k)
	OS.kill(OS.get_process_id())


## So many seconds.
func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


## A key goes down or up.
func _key(key: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = key as Key
	e.physical_keycode = key as Key
	e.pressed = down
	Input.parse_input_event(e)


## What is seen now.
func _picture(name_: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_%s.png" % [_out, name_])
