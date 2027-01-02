extends SceneTree
## Does Jack glide evenly over the picture when more pictures are drawn than there are rounds?
## --fixed-fps 120 -s port/even_check.gd -- ROOM X,Y,Z,DEGREES STICK_X STICK_Y        (or 144, 60, ..)
## He runs for two seconds and a half. Of every picture drawn after the first half second it is noted where his body and the camera are, and each step from picture
## to picture is compared with what the game's own rounds ask for there: its share of the round it lies in. Told are the greatest difference in cm and how uneven
## the steps are on the picture itself (his place as the camera sees it, in points of a picture 1080 high, second differences).

var _field: PortField
var _rows: Array = []              # [round, share, his place, camera's place, his place in the picture]


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## Lets Jack go for 150 rounds and compares each picture with the two rounds it lies between, and the steps from picture to picture with one another.
func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	_field = PortField.new()
	root.add_child(_field)
	_field.state = PortState.new()
	if not _field.start(data, Mods.new("", true), args[0], 1):
		print("room %s cannot be opened" % args[0])
		OS.kill(OS.get_process_id())
		return
	var p := args[1].split_floats(",")
	_field.jack.at = Vector3(p[0], p[1], p[2])
	_field.jack.heading = deg_to_rad(p[3])
	_field.jack.wish_heading = _field.jack.heading
	_field._jumped = true
	_field.hand = Vector2(float(args[2]), float(args[3]))
	var began := Engine.get_physics_frames()
	var rounds := {}                                     # round -> [his place, camera's place] at its end
	while Engine.get_physics_frames() - began < 150 and _field.room.id == args[0] and not _field._busy:      # behind a door it is over
		await process_frame                                  # comes before the drawing of this picture; the field has not been there yet
		var r := Engine.get_physics_frames() - began
		if _field._is and not rounds.has(r):
			rounds[r] = [_field._is[0].origin * 100, _field._eye_is[0] * 100, _field._was[0].origin * 100, _field._eye_was[0] * 100]
		_rows.append([r, Engine.get_physics_interpolation_fraction(), _field.figure._root * 100, _field.camera.position * 100,
			_field.camera.unproject_position(_field.figure._root + Vector3(0, 0.8, 0)) * 1080.0 / root.get_visible_rect().size.y])
	var n := 0
	var worst := [0.0, 0.0]
	var shares := {}
	var off := 0.0
	var rough := 0.0
	var steps: Array[float] = []
	for i in range(2, _rows.size() - 4):
		var a: Array = _rows[i]                              # what is drawn there was made in the picture before: _process runs after this
		var b: Array = _rows[i - 1]
		if a[0] < 30:
			continue
		n += 1
		shares[snappedf(a[1], 0.01)] = shares.get(snappedf(a[1], 0.01), 0) + 1
		var k: int = b[0]                                    # the round and share with which it was made
		if rounds.has(k):
			for w in 2:
				var ought: Vector3 = (rounds[k][w + 2] as Vector3).lerp(rounds[k][w], b[1])
				worst[w] = maxf(worst[w], ought.distance_to(a[2 + w]))
		var go: Vector2 = a[4] - b[4]
		var before: Vector2 = b[4] - (_rows[i - 2][4] as Vector2)
		rough = maxf(rough, (go - before).length())
		off += (go - before).length()
		steps.append((a[2] as Vector3).distance_to(b[2]))
	if steps.is_empty():
		print("even_check: NO VERDICT, no samples after warmup in room ", args[0])
		quit(1)
		return
	steps.sort()
	print("%s: %d pictures in %d rounds, shares %s" % [args[0], n, _rows[-1][0] - 30, shares])
	print("his place off by at most %.3f cm, camera %.3f cm; step from picture to picture %.2f to %.2f cm, middle %.2f; change of step in the picture at most %.2f points, usual %.2f" % [worst[0], worst[1], steps[0], steps[-1], steps[steps.size() / 2], rough, off / maxi(n, 1)])
	OS.kill(OS.get_process_id())
