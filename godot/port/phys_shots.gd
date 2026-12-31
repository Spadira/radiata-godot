extends SceneTree
## Jack is put somewhere, led by a stick, and photographed:  -s port/phys_shots.gd -- ROOM X,Y,Z,DEGREES "ROUND X Y;ROUND X Y;.." OUT FIRST EVERY MANY [clock=HOUR] [near=CM] [who=PERSON]
## The stick (x right, y down, -1 to 1) counts from its round on. Leaves OUT_00.png and so on, and prints where he is at each and what his feet have raised so far.
## near: the camera of this program stands so far beside him instead of the game's. who: not Jack but somebody of the room is looked at.

var _field: PortField


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## Puts him there, leads him by the plan, round by round, and saves the pictures that are asked for.
func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var clock := 10.0
	var near := 0.0
	var who := 1
	for a in args:
		if a.begins_with("clock="):
			clock = float(a.substr(6))
		if a.begins_with("near="):
			near = float(a.substr(5))
		if a.begins_with("who="):
			who = int(a.substr(4))
	PortField.silent = true
	_field = PortField.new()
	root.add_child(_field)
	_field.state = PortState.new()
	if not _field.start(data, Mods.new("", true), args[0], 1):
		print("room %s cannot be opened" % args[0])
		OS.kill(OS.get_process_id())
		return
	_field.state.clock = int(clock * 216000)
	_field.people.follow_clock(true)
	var p := args[1].split_floats(",")
	_field.jack.at = Vector3(p[0], p[1], p[2])
	_field.jack.heading = deg_to_rad(p[3])
	_field.jack.wish_heading = _field.jack.heading
	_field._jumped = true
	_field.set_physics_process(false)
	_field.set_process(false)
	var plan := {}
	for x in args[2].split(";"):
		var n := x.split_floats(" ")
		plan[int(n[0])] = Vector2(n[1], n[2])
	var first := int(args[4])
	var every := int(args[5])
	var many := int(args[6])
	_field.hand = Vector2.ZERO
	var taken := 0
	for i in first + every * (many - 1) + 1:
		if plan.has(i):
			_field.hand = plan[i]
		_field._physics_process(1 / 60.0)
		_field._process(1 / 60.0)
		if i >= first and (i - first) % every == 0:
			var a := _field.people._walker(who)
			if near and a:
				var m := Vector3(a.at.x, -a.at.y, -a.at.z) * 0.01
				_field.camera.look_at_from_position(m + Vector3(0.75, 0.45, 0.6) * near * 0.01, m + Vector3(0, 0.3, 0))
				_field.camera.fov = 45
				_field.people.steps.tread.show_between(1, _field.camera.global_basis)
			await process_frame
			await process_frame
			root.get_texture().get_image().save_png("%s_%02d.png" % [args[3], taken])
			var j := _field.jack
			print("%d round %d: Jack %s movement %d, ground %x, raised %s" % [taken, i, j.at.snappedf(0.1), j.moves.now, j.ground.word, _field.people.steps.tread.made])
			taken += 1
	OS.kill(OS.get_process_id())
