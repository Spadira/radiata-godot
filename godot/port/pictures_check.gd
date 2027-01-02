extends SceneTree
## Pictures in rooms that slide or are films:  --headless -s port/pictures_check.gd [-- ROOM ...]
## Every figure of data/face_films.json closes and opens its eyes through all its pictures.
## Every room of data/moving_pictures.json: each thing is found with a surface that shows its picture, slides at the even speed of its keys and wraps round, and a film shows its steps for as long as the file says.

var wrong := 0  # how many tests failed


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## Prints what is not right.
func _say(ok: bool, what: String) -> void:
	if not ok:
		wrong += 1
		print("WRONG  ", what)


## All rooms, then the three ways a film can end.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new(data.path_join("../mods"), true)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("moving_pictures.json")))
	var asked := OS.get_cmdline_user_args()
	var things := 0
	for id: String in all:
		if asked and not id in asked:
			continue
		var folder := data.path_join("rooms").path_join(id)
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("walk.json")))
		var room := Room.open(data, id, mods)
		var motion := PortMotion.open(folder, info, 0)
		motion.pictures = PortPictures.open(data, id, room, info, mods)
		for k in motion.pictures._moving.size():
			_one(id, motion, k)
			things += 1
		await _orders(id, motion)
		room.free()
	if not asked:
		_faces(data, mods)
	_ways()
	print(preload("res://port/verdict.gd").line("pictures_check", things, wrong, "things in rooms"))
	OS.kill(OS.get_process_id())


## Picture k of this room through 700 rounds of its own time.
func _one(id: String, motion: PortMotion, k: int) -> void:
	var p := motion.pictures
	var m := p._moving[k]
	var name_ := "%s %s" % [id, motion._names[m.node]]
	_say(m.on.all(func(l: Array) -> bool: return not l.is_empty()), "%s: no surface shows the picture" % name_)
	for t in 700:
		PortPictures.set_time(m, t)
		if m.film:
			var left := t % m.length                             # none on the disc stays at its end
			if m.end == 1 and t / m.length & 1:
				left = m.length - 1 - left
			var step := 0
			while left >= m.steps[step][0]:
				left -= m.steps[step][0]
				step += 1
			_say(m.now.x == step, "%s at %d: step %d, should be %d" % [name_, t, m.now.x, step])
			_say(m.on[0][0].get_shader_parameter("picture") == m.steps[step][1][0] and m.steps[step][1][0] != null, "%s at %d: another picture" % [name_, t])
		else:
			for x: Array in m.tracks:
				var track: PortTrack = x[1]
				var last: int = track.keys.size() - 1
				var speed: float = (track.keys[last][0] - track.keys[0][0]) / (track.times[last] - track.times[0])
				var off := posmod(m.now[x[0]] - roundi(speed * t), int(m.size[x[0]]))
				_say(mini(off, int(m.size[x[0]]) - off) <= 1, "%s at %d: slid %d, should be %.1f" % [name_, t, m.now[x[0]], speed * t])
			_say(m.on[0][0].get_shader_parameter("shift") == Vector2(m.now) / m.size, "%s at %d: the surface has another shift" % [name_, t])
	PortPictures.set_time(m, 0)


## The room's motion moves what goes by itself; what waits for an order rests until one comes.
func _orders(id: String, motion: PortMotion) -> void:
	var p := motion.pictures
	var was := p._moving.map(func(m: PortPictures.Moving) -> Vector2i: return m.now)
	for i in 40:
		motion.step(0)
	for k in p._moving.size():
		var m := p._moving[k]
		_say((m.now != was[k]) == (m.goes == PortPictures.OWN) or m.film, "%s %s: moved %s by itself" % [id, motion._names[m.node], m.now != was[k]])
		if m.goes == PortPictures.ORDER:
			motion.play(motion._names[m.node], 0, 0, 100, 1, 0)
	for i in 40:
		motion.step(0)
	for k in p._moving.size():
		var m := p._moving[k]
		_say(m.goes != PortPictures.ORDER or m.now != was[k], "%s %s: an order does not move it" % [id, motion._names[m.node]])
	await process_frame


## The lids of all figures that have pictures for them: once shut and open again.
func _faces(data: String, mods: Mods) -> void:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("face_films.json")))
	var blink := 0
	for file: String in all:
		var figure := Person.open(data, file, mods)
		var face := PortFace.open(data, file, PortMoves.open(data, file), figure)
		if not face or not face._of["face"]:                  # the original does not look for its shapes either
			print("%s: its face does not move" % file)
			figure.free()
			continue
		var m: PortPictures.Moving = face._films[PortFace.LIDS]
		_say(m.on.all(func(l: Array) -> bool: return not l.is_empty()), "%s: no surface shows the lids" % file)
		face._step_face()                                  # takes the first expression
		face._blink = 0
		var seen := ""
		var open_: Texture2D = m.steps[0][1][0]
		for i in 14:
			face._blink = 1000 if i else 0
			face._step_face()
			face.show(figure)
			var now: Texture2D = m.on[0][0].get_shader_parameter("picture")
			_say(now == m.steps[m.now.x][1][0] and now != null, "%s: another picture than its step" % file)
			if not seen.ends_with(str(m.now.x)):
				seen += str(m.now.x)
		if face._of["pause"]:
			_say(seen == "01210" or seen == "1210", "%s: its lids went %s" % [file, seen])
			_say(m.on[0][0].get_shader_parameter("picture") == open_, "%s: its eyes stay shut" % file)
			blink += 1
		figure.free()
	print("%d figures blink" % blink)


## A film of 3 and 5 rounds: again from the start, back, stays; also before its beginning.
func _ways() -> void:
	var m := PortPictures.Moving.new()
	m.length = 8
	m.steps = [[3, []], [5, []]]
	for x: Array in [[0, "0001111100011111"], [1, "0001111111111000"], [2, "0001111111111111"]]:
		m.end = x[0]
		var got := ""
		for t in 16:
			got += str(PortPictures.step_of(m, t))
		_say(got == x[1], "way %d: %s, should be %s" % [x[0], got, x[1]])
	m.end = 2
	_say(PortPictures.step_of(m, -1) == 1, "PictureStrip_Choose reads negative time as unsigned before selecting the final picture")
