extends SceneTree
## Faces in a fight against recordings of the original:  -s port/fight_faces_check.gd -- FILE..  (one round of a recording is two of ours)
## FILE holds {room, who, rounds: [{"person#copy": [x, y, z, turn, movement, time, expression, shape of the lids, bits of the face, [strength of shapes 0 to 15, -1 = there is none]]}]}.
## Everybody makes the movements he made there; his expression and the shapes that belong to it have to follow in the same round, give or take one. Blinking and
## talking go by chance and are left out: shapes 1 to 4, and the lids unless a movement keeps them shut.

var without := false               # "without" among the arguments: the orders are not carried out, so that one sees the check would notice

const NEAR := 21.0                 # percent: one step of a shape, as the recording may lie one round beside ours
const STRENGTH := 9                # place of the shapes in a row of the recording
const SHUT := 4                    # bit of the face: lids are kept shut
const GLIDES := 7                  # recorded rounds a face takes to a new expression at most; what is left of the last movement is not compared before that


## Every file.
func _init() -> void:
	PortFight.recorded_rate = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var wrong := 0
	var files := 0
	without = "without" in OS.get_cmdline_user_args()
	for path in OS.get_cmdline_user_args():
		if path == "without":
			continue
		var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		files += 1
		wrong += _compare(data, r, path.get_base_dir().get_file())
	print(preload("res://port/verdict.gd").line("fight_faces_check", files, wrong, "recordings"))
	OS.kill(OS.get_process_id())


## One recording: 1 if fewer than 97 of 100 rounds are alike.
func _compare(data: String, r: Dictionary, name: String) -> int:
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var w: Dictionary = r["who"][k]
		var one := {who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(w["place"]), 20, int(w["bits"])]}
		if w["worn"] is Array:
			one["worn"] = w["worn"].map(func(n: float) -> int: return int(n))
		clothes[one.who] = int(w["clothes"])
		order.append(one)
	var fight := PortFight.new(data)
	var walk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))
	fight.begin(data, Mods.new("", false), PortGround.open(walk), order, [1], 1, clothes, true)
	var sound := PortSound.new()
	var show := PortFightShow.open(data, Mods.new("", false), fight, sound)
	var asks := show.asks
	var all := 0
	var same := 0
	var shut := 0                                        # rounds with lids kept shut there, and here as well
	var shut_here := 0
	var told := 0
	var worn := {}                                       # expression of the original -> rounds
	for f in fight.fighters:
		var key := "%d#%d" % [f.id, f.copy]
		var face := f.actor.face
		if not face or not face._of["face"]:
			continue
		show._read_orders(f)
		var m := f.actor.moves
		var before: Array = []
		var since := 0                                   # recorded rounds since the first movement that began in front of us
		for x: Dictionary in r["rounds"]:
			var o: Array = x.get(key, [])
			if o.size() <= STRENGTH or o[STRENGTH].max() < 0 or not m.has(int(o[4])):      # who has no shapes there has none to compare
				continue
			var anew: bool = not before or before[4] != o[4] or before[5] > o[5] + 1
			if anew:
				m.begin(int(o[4]))
				since += int(before != [])
			elif since:
				since += 1
			for half in 2:
				m.time = maxf(o[5] - 1 + half, 0.0 if anew else before[5]) if o[5] >= 0 else o[5]      # never back: that would mean it begins once more
				if not without:
					asks.step(f)
				face.step()
			before = o
			if since < GLIDES:
				continue
			var there: Array = o[STRENGTH]
			var off := []
			for i in range(5, 16):
				var s: PortFace.Shape = face._shapes.get(i)
				var here := s.now if s else 0.0          # a shape that is missing here never moves
				if there[i] >= 0 and i != int(o[7]) and absf(here - there[i]) > NEAR:
					off.append([i, here, there[i]])
			if int(o[8]) & SHUT and there[int(o[7])] == 100:
				shut += 1
				shut_here += int(face._shapes[face._lids].now > 75)
			worn[int(o[6])] = worn.get(int(o[6]), 0) + 1
			all += 1
			same += int(not off)
			if off and told < 8:
				told += 1
				print("   %s movement %d at %.0f: expression %d, there %d; shape, here, there: %s" % [key, o[4], o[5], face._expression, o[6], off])
	var fine := all > 0 and same >= all * 0.97 and shut_here >= shut * 0.95
	print("%s  %s: %d of %d rounds alike, lids shut %d of %d, expressions there %s" % ["right" if fine else "WRONG", name, same, all, shut_here, shut, worn])
	sound.free()
	return int(not fine)
