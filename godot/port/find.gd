extends SceneTree
## For every Nth picture of a recording: which movement at which time gives that pose?  -s port/find.gd -- FILE.json STEP [FROM] [TO]
## FROM and TO are places in its list of pictures, the last one is left out; without them the whole recording.
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(a[0]))
	var mv := PortMoves.open(data, r["figure"])
	var names: Array = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("persons/%s/person.json" % r["figure"])))["nodes"]
	var bones := []
	for n in ["Bip01", "Bip01 L Foot", "Bip01 R Foot", "Bip01 L Toe0", "Bip01 R Toe0", "Bip01 L Hand", "Bip01 R Hand", "Bip01 Head"]:
		bones.append(names.find(n))
	for k in range(int(a[2]) if a.size() > 2 else 0, int(a[3]) if a.size() > 3 else r["nodes"].size(), int(a[1])):
		var flat := PackedFloat32Array(r["nodes"][k])
		var real := []
		for i: int in bones:
			real.append(Person.matrix(flat, i * 12).origin - Person.matrix(flat, 0).origin)
		var best := [INF]
		for n: int in mv.moves:
			if n not in [1, 3, 4, 33, 34, 63, 64]: continue
			mv.now = n
			var t := 0.0
			while t <= mv.moves[n].length:
				mv.time = t
				mv.pose()
				var m := mv.matrices(Vector3.ZERO, r["jack"][k][3])
				var far := []
				var sum := 0.0
				for i in bones.size():
					var d: Vector3 = (m[bones[i]].origin - real[i]) * 100
					far.append(d.snappedf(0.1))
					sum += d.length()
				if sum < best[0]:
					best = [snappedf(sum, 0.1), n, t, far]
				t += 0.4
		print(k + int(r["first"]), " ", best)
	quit()
