extends SceneTree
## Do fades from a colour begin at the full colour, do corners begin later where a scene says so, and does a film lie where it should?  godot --headless -s port/fade_check.gd
## Rounds counted by hand from Cmd67_Fade, FadeColour_Start and FadeColour_Draw, MoviePictures_BuildList. With a folder behind -- (and a window) also a picture of a fade by corners.

var _wrong := 0


## One comparison.
func _say(ok: bool, what: String) -> void:
	print("%s %s" % ["right" if ok else "WRONG", what])
	_wrong += int(not ok)


## Gives the people one command 67: marks in the upper half, rounds in the lower.
func _order(p: PortPeople, marks: int, rounds: int) -> void:
	p.command(0x67, 0, [marks << 16 | rounds], PortScripts.Run.new())


## The change of a colour or an opacity: its first round shows the beginning, its last the end; one without an end shows both again.
func _paints() -> void:
	for again: bool in [false, true]:
		var p := PortPaint.new()
		p.set_out(PortPaint.WHOLE, 0, [], Vector3.ZERO, Vector3.ONE, 4, false, again)
		var seen := []
		for i in 7:
			p.step()
			seen.append(p.value(PortPaint.WHOLE, 0, -1).x)
		_say(seen == ([0.0, 0.25, 0.5, 0.75, 1.0, 0.0, 0.25] if again else [0.0, 0.25, 0.5, 0.75, 1.0, 1.0, 1.0]), "%s in 4 rounds: %s" % ["over and over" if again else "once", seen])
		_say(p.fades.is_empty() != again, "and it is over" if not again else "and goes on")


## All of it.
func _initialize() -> void:
	await process_frame
	_paints()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	var p := field.people
	p.dark = 0
	p.fade(0, 0)
	_order(p, 0, 20)
	_say(p.dark == 1, "from black on a bright picture: begins black")
	for i in 10:
		p._go_dark()
	_say(absf(p.dark - 0.5) < 0.01, "half bright after half the time: %.2f" % p.dark)
	_order(p, 0x1000, 0)
	_say(p.dark == 0, "no time: bright at once")
	_order(p, 0x103, 120)                                # pattern 1, stays: the lower corners wait half the time
	for i in 60:
		p._go_dark()
	_say(p.dark_corners.size() == 4 and absf(p.dark_corners[0] - 0.5) < 0.02 and p.dark_corners[2] < 0.02, "the upper corners half dark, the lower ones about to begin: %s" % p.dark_corners)
	if OS.get_cmdline_user_args():
		field._busy = false
		field._dark.follow(p)
		field.set_process(false)
		for i in 5:
			await process_frame
		root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join("fade.png"))
	for i in 119:
		p._go_dark()
	_say(p.dark < 1, "and it is not over before one and a half times the time: %.3f" % p.dark)
	for i in 2:
		p._go_dark()
	_say(p.dark == 1 and p.dark_corners.is_empty(), "then all is dark")
	var seen := PortFade.corners(0.5, 0, 6)              # 1.7 times the time, half of it gone
	_say(absf(seen[2] - 0.15) < 0.01 and absf(seen[0] - 0.65) < 0.01, "towards bright the lower left corner leads: %s" % seen)
	var all := PortFilmPane.place(Vector2(640, 480))
	_say(absf(all.size.x - 640) < 0.5 and absf(all.size.y - 517) < 1, "a film fills the width, and a little is lost above and below: %s" % all)
	all = PortFilmPane.place(Vector2(1920, 1080))
	_say(absf(all.size.x - 1940) < 3 and all.size.y > 1300, "on a wide picture the whole width and a little more: %s" % all)
	var show := p.show
	if FileAccess.file_exists(data.path_join("films/8.ogv")):
		show.music_plays = true
		show.command(0x7c, 0, [8])
		show.step()
		_say(show.silent, "film 8 while music plays: silent")
		show.music_plays = false
		show.step()
		_say(not show.silent, "without music it is heard")
		show.end_film()
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
