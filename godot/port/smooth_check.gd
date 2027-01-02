extends SceneTree
## Does everybody move evenly?  -s port/smooth_check.gd -- WHAT,WHAT,.. SECONDS [log=1017,..] [only=1017,..] [early=ROUNDS] [each] [room=where a scene begins] [flags=19e,..] [jack=x,z] [dir=FOLDER]
## WHAT: room@hours, or a saved game KEY of FOLDER, or FILE:SCRIPT of a scene. Notes every round where everybody stands, looks and what their parts do, and lists jumps:
## a place more than 40 cm, a heading more than 20 degrees, a part that turns more than 60 or moves more than 40 cm against the figure within one round.

var log_of := []  # persons whose way is printed every ten rounds
var worst := {}  # kind of jump -> [how often, first round, how large]
var each := false                  # every jump of a figure, not only the first
var early := 0                     # so many rounds are shown one by one
var _eye := Vector3.ZERO  # where the camera was in the round before
var _cut := ""  # words for a jump in a round in which the picture cuts too
var only := []                     # only jumps of these; empty = of everybody


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Every WHAT for so many seconds.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new(data.path_join("../mods"), false)
	var dir := ""
	var from := "a3"
	for a in args:
		if a.begins_with("log="):
			log_of = Array(a.substr(4).split(",")).map(func(x: String) -> int: return int(x))
		if a.begins_with("only="):
			only = Array(a.substr(5).split(",")).map(func(x: String) -> int: return int(x))
		if a.begins_with("early="):
			early = int(a.substr(6))
		each = each or a == "each"
		if a.begins_with("room="):
			from = a.substr(5)
		if a.begins_with("dir="):
			dir = a.substr(4)
	PortField.silent = true
	for what in args[0].split(","):
		var field: PortField
		worst = {}
		if "@" in what or ":" in what:
			field = PortField.new()
			root.add_child(field)
			field.state = PortState.new()
			for a in args:
				if a.begins_with("flags="):
					for x in a.substr(6).split(","):
						field.state.set_flag(x.hex_to_int(), 0, 1)
			if not field.start(data, mods, what.get_slice("@", 0) if "@" in what else from, 1):
				print(what, " cannot be opened")
				field.free()
				continue
			if "@" in what:
				field.state.clock = int(float(what.get_slice("@", 1)) * 216000)
				field.people.follow_clock(true)
			else:
				field.people.play_scene(int(what.get_slice(":", 0)), int(what.get_slice(":", 1)))
		else:
			var d := PortSaveOriginal.read(dir.path_join(what + ".save"), data)
			var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(what + ".json")))
			d.room = m.room
			d.by_bed = false
			for w: Array in m.who:
				if w[0] == 1:
					d.at = w.slice(2, 5)
					d.heading = 2 * atan2(w[5][1], w[5][3])
			field = PortSave.go_on(root, d, data, mods)
			field.state.clock = int(m.clock)
		field.set_physics_process(false)
		for a in args:
			if a.begins_with("jack="):
				field.jack.at = Vector3(float(a.substr(5).get_slice(",", 0)), 0, float(a.get_slice(",", 1)))
				field.jack._find_ground()
		var before := {}
		var scene := ":" in what
		var idle := 0
		var again := false
		for i in int(float(args[1]) * 60):
			if scene and i % 20 == 0:
				field._talk = true
			field._physics_process(1 / 60.0)
			if each:                                          # the camera moves with the picture
				field._process(1 / 60.0)
			if i % 60 == 0:
				await process_frame
			idle = 0 if field.people.scripts.running(1, -1) else idle + 1
			if scene and idle > 1 and not again and field.people._of_scene.get(what.get_slice(":", 1), {}).get("", []).has(float(0x1f40)):
				again = true                                      # first it made room and people ready, now it plays as in the game
				field.people.play_scene(int(what.get_slice(":", 0)), int(what.get_slice(":", 1)), false)
				print("  begins at %d" % i)
			if scene and idle > 300:
				print("  scene over after %d" % i)
				break
			_look(field, i, before)
		print("%s: %d kinds of jumps" % [what, worst.size()])
		for k: String in worst:
			print("  %s  %s" % [k, worst[k]])
		field.free()
	OS.kill(OS.get_process_id())


## Compares everybody with the round before. before: person -> [place, heading, movement, parts, whom he hangs on].
func _look(field: PortField, i: int, before: Dictionary) -> void:
	var now := {}
	var cut := field.camera and _eye.distance_to(field.camera.global_position) > 0.5
	if field.camera:
		_eye = field.camera.global_position
	_cut = " (the picture cuts)" if cut else ""
	if cut and each:
		print("  round %d: cut to %s" % [i, _eye.snappedf(0.01)])
	for one: PortPeople.One in field.people.ones.values():
		var a := one.actor
		if not a or not a.shown or not a._is or only and not only.has(one.id & 0xffff):
			continue
		now[one.id] = [a.at, a.heading, a.moves.now, a._is.duplicate(), a.hung_on]
		var name_of := "%d.%d" % [one.id & 0xffff, one.id >> 16]
		if log_of.has(one.id & 0xffff) and (i % 10 == 0 or i < early):
			var o: Vector3 = a._is[0].origin * 100
			print("%5d %s at %s heading %.1f wish %.1f move %d time %.1f order %d to %d/%d hung %d.%d root %s speed %.2f hurry %.2f held %s" % [i, name_of, a.at.snappedf(0.1), rad_to_deg(a.heading), rad_to_deg(a.get("wish")) if a is PortBeast else 0.0, a.moves.now, a.moves.time, a.order, a.to, a.route.size(), a.hung_on & 0xffff, a.hung_on >> 16, o.snappedf(0.1), a.moves.speed, a.hurry, a.held])
		if not before.has(one.id):
			if i > 0:
				_note("%s comes" % name_of, i, 0)
			continue
		var b: Array = before[one.id]
		var gone: float = (a.at - b[0]).length()
		if gone > 40:
			_note("%s place, move %d%s" % [name_of, a.moves.now, _cut], i, gone)
		var turned := absf(rad_to_deg(wrapf(a.heading - b[1], -PI, PI)))
		if turned > 20:
			_note("%s heading, move %d%s" % [name_of, a.moves.now, _cut], i, turned)
		if b[3].size() == a._is.size():
			var was_root: Transform3D = (b[3][0] as Transform3D).affine_inverse()
			var root_now: Transform3D = a._is[0].affine_inverse()
			for n in range(1, a._is.size()):
				var p: Transform3D = was_root * b[3][n]
				var q: Transform3D = root_now * a._is[n]
				if is_zero_approx(p.basis.determinant()) or is_zero_approx(q.basis.determinant()):
					continue
				var far := (p.origin - q.origin).length() * 100
				var angle := rad_to_deg(p.basis.get_rotation_quaternion().angle_to(q.basis.get_rotation_quaternion()))
				if far > 40 or angle > 60:
					_note("%s part %s, move %d after %d" % [name_of, a.moves._numbers.find_key(n), a.moves.now, b[2]], i, maxf(far, angle))
	for id: int in before:
		if not now.has(id):
			_note("%d.%d goes" % [id & 0xffff, id >> 16], i, 0)
	before.clear()
	before.merge(now)


## Keeps a jump, with others of its kind.
func _note(what: String, i: int, much: float) -> void:
	if each and not " part " in what:
		print("  round %d: %s %.1f" % [i, what, much])
	if not worst.has(what):
		worst[what] = [0, i, 0.0]
	worst[what][0] += 1
	worst[what][2] = maxf(worst[what][2], much)
