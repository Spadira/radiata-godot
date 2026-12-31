extends SceneTree
## Plays from the title on as somebody at the keyboard does, by made-up key strokes, and takes pictures:
## -s port/user_film.gd -- FOLDER/NAME EVERY LENGTH "SECOND:KEY[:HELD];.."  KEY: Up, Enter, E, .. or fight:PERSON+PERSON; then perhaps a folder with memory cards of the original

var _field: PortField  # the game, once it runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## A key goes down or up.
func _key(name_of: String, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = OS.find_keycode_from_string(name_of)
	e.physical_keycode = e.keycode
	e.pressed = down
	Input.parse_input_event(e)


## Presses what is asked for at its second, takes a picture every so often, and tells when the picture stood still for more than 80 ms.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortSave.folder = "user://user_film"
	if args.size() > 4:
		PortSave.cards = args[4]
	await process_frame
	PortTitle.open(root, data, Mods.new(data.path_join("../mods"), false))
	var to_do: Array = []
	for a in args[3].split(";", false):
		var p := a.split(":")
		if p[1] == "fight":
			to_do.append([float(p[0]) * 60, p[1], p[2]])
			continue
		to_do.append([float(p[0]) * 60, p[1], true])
		to_do.append([(float(p[0]) + (float(p[2]) if p.size() > 2 else 0.1)) * 60, p[1], false])
	to_do.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var every := int(float(args[1]) * 60)
	var last := Time.get_ticks_usec()
	for t in int(float(args[2]) * 60):
		while to_do and to_do[0][0] <= t:
			var d: Array = to_do.pop_front()
			if d[1] == "fight":
				_fight(d[2])
			else:
				_key(d[1], d[2])
		await physics_frame
		var now := Time.get_ticks_usec()
		if now - last > 80000:
			print("%.1f s: stood still for %d ms" % [t / 60.0, (now - last) / 1000])
		last = now
		if t % every == 0:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s_%05d.png" % [args[0], t])
			last = Time.get_ticks_usec()
	OS.kill(OS.get_process_id())


## Orders a fight against these, with "+" between them.
func _fight(whom: String) -> void:
	for n in root.get_children():
		if n is PortField:
			_field = n
	if not _field:
		return
	_field.people.days.back = _field.people.room
	_field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in whom.split("+"):
		_field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	_field.people.days.fighting = true
