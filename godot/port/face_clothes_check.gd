extends SceneTree
## Rules about heads and faces outside of fights: every figure has its own table (scripts/heads.json: "1084_7" goes before "1084"), clothes without one have that of the first,
## time 0 puts the head straight at once and any other way back glides (Cmd2d_LookAt), and somebody can look beside another one (Head_SetOffset).
## godot --headless --path godot -s port/face_clothes_check.gd [-- another heads.json]

## People of whom everybody is the one given here.
class People:
	extends PortPeople
	var who: PortActor

	## Everybody asked for is the one of this check.
	func _walker(_id: int) -> PortJack:
		return who

var _bad := 0


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## Counts and prints what is wrong.
func _say(right: bool, words: String) -> void:
	if not right:
		_bad += 1
		print("WRONG  ", words)


## Speech: one loud round opens the mouth once, however long the pause after it; without a loud round it stays shut; held still it does not open, and nothing is left over from that.
func _mouth(face: PortFace) -> void:
	var openings := [0]
	## Rounds of which the first `loud` are loud; how often the wait began anew is how often a shape was chosen.
	var speak := func(rounds: int, loud: int) -> int:
		openings[0] = 0
		for i in rounds:
			face.talks = i < loud
			var before := face._mouth_time
			face._step_mouth()
			if face._mouth_time > before:
				openings[0] += 1
			for k: int in face._shapes:
				face._shapes[k].step()
		return openings[0]
	face.mouth(12, 9, 5)
	speak.call(20, 1)
	for k in 50:
		var n: int = speak.call(40, 1)
		_say(n == 1, "one loud round in 40: the mouth opened %d times" % n)
	_say(speak.call(100, 0) == 0, "it opens without a sound")
	var many: int = speak.call(280, 280)
	_say(many >= 280 / 14 and many <= 280 / 9 + 1, "280 loud rounds: %d times" % many)
	face.mouth(13)
	speak.call(20, 20)
	face.mouth(12)
	_say(speak.call(40, 0) == 0, "what was said while it was held still opens it afterwards")


## The tables of all figures, then command 2d: the head of one person and another one to look at.
func _run() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var from := OS.get_cmdline_user_args()
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from[0] if from else data.path_join("scripts/heads.json")))
	PortFace._all = all
	var own := 0
	for file: String in all:
		if not "_" in file:
			continue
		own += 1
		var face := PortFace.open(data, file, PortMoves.open(data, file), null)
		_say(face == null if all[file].is_empty() else face != null and face._of == all[file], "%s: not its own table" % file)
	print("%d figures with a table of their own%s" % [own, "" if own else ": the data are of the old form"])
	var second := PortFace.open(data, "1083_1", PortMoves.open(data, "1083_1"), null)
	_say(second != null and second._of == all["1083"], "1083_1: not the table of the first clothes")
	_mouth(PortFace.open(data, "1084", PortMoves.open(data, "1084"), null))
	# command 2d: the head of one person, another one to look at
	var people := People.new()
	people.scripts = PortScripts.new()
	var one := PortActor.new()
	one.moves = PortMoves.open(data, "1084")
	one.face = PortFace.open(data, "1084", one.moves, null)
	one.face.turn(Vector2(0.1, 0.4), false)
	one.face.bend(one.moves, Vector3.ZERO, 0)
	var turned := Vector2(one.face.x, one.face.y)
	people._look(one, 0, PackedInt64Array([0x200]), null)
	one.face.bend(one.moves, Vector3.ZERO, 0)
	_say(turned.length() > 0.1 and Vector2(one.face.x, one.face.y).is_zero_approx(), "time 0: the head is at %s, was at %s" % [Vector2(one.face.x, one.face.y), turned])
	one.face.turn(Vector2(0.1, 0.4), false)
	one.face.bend(one.moves, Vector3.ZERO, 0)
	people._look(one, 0, PackedInt64Array([1 << 16 | 0x200 | 15]), null)
	one.face.bend(one.moves, Vector3.ZERO, 0)
	_say(Vector2(one.face.x, one.face.y).length() > 0.1, "any other way back does not glide")
	# a text that orders the picture of the eyes
	people.message = PortMessage.new()
	people.who = one
	var seen := []
	for order: int in [0xc02, 0xc04, 0xc01]:
		people.message.start(0, [[1], [{who = 1, text = "?", wait = -1, key = true, faces = [[1, order]]}]], func(_who: int) -> String: return "", 0)
		people.message.step(false)
		people._show_faces()
		seen.append(one.face._quarter)
	_say(seen == [2, 2, 1], "eyes by the text, a fifth quarter there is not: %s" % [seen])
	people.message.free()
	# 120 above the head of the other one, along the axes of the room and along his own
	people.who = PortActor.new()
	people.who.moves = PortMoves.open(data, "1084")
	people.who.at = Vector3(300, 0, 0)
	people.who.heading = PI / 2
	people.who.note()
	var words := PackedInt64Array([1 << 16 | 0x600 | 1, 0x42c80000, 0xc2f00000, 0, 0])      # offset 100, -120, 0
	for own_axes in 2:
		people._look(one, own_axes << 11, words, PortScripts.Run.new())
		var beside: Vector3 = one.face._target.call() - people.who.head_at()
		var want := Vector3(0, -120, -100) if own_axes else Vector3(100, -120, 0)
		_say(beside.distance_to(want) < 0.01, "offset of who is looked at: %s, wanted %s" % [beside, want])
	print("%d WRONG" % _bad)
	OS.kill(OS.get_process_id())
