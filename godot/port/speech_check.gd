extends SceneTree
## Pictures of what somebody says, with one, two and three lines, and of questions:  -s port/speech_check.gd -- FOLDER


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Five pictures: one line, two lines, three answers, a question with two, and a line of which a recording of the original exists (before the friends are chosen).
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var to := OS.get_cmdline_user_args()[0]
	await process_frame
	var field := PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.set_physics_process(false)
	for i in 60:                                         # until the room is bright
		field._physics_process(1 / 60.0)
	var m := field.people.message
	var name_of := func(_n: int) -> String: return "Jack"
	var page := func(text: String, more := {}) -> Array: return [[0], [{who = 1, text = text, wait = -1, key = true}.merged(more, true)]]
	var all := [page.call("This is one line of speech, isn't it?"), page.call("The first line is this one here,\nand there is a second line."), page.call("Here are three lines of speech:\nthis one is in the middle,\nand this one is the last."), page.call("Save\nSleep\nCancel", {who = 0, choices = 3}), page.call("Shall we go on?\nYes\nNo", {who = 0, choices = 2}), page.call("Hmm, who should I choose?")]
	for i in all.size():
		m.ask_with(int(i == 4), 4 if i == 3 else 2, 0)
		m.start(1, all[i], name_of, 1)
		for k in 240:
			m.step(false, 1 if i == 4 and k == 60 else 0)
		for k in 20:
			await process_frame
		root.get_texture().get_image().save_png(to.path_join("speech_%d.png" % i))
	print("waits for a button: ", m._look._waits, ", the corner: ", m._look._corner.place if m._look._corner else null, ", pieces ", m._look._corner.pieces.map(func(p: PortFlat.Piece) -> Array: return [p.at, p.size, p.cut, p.kind, p.palette, p.bits, p.colours[0]]) if m._look._corner else [])
	print("looks: ", m._look != null, ", letters: ", PortLetters.of(data) != null)
	OS.kill(OS.get_process_id())
