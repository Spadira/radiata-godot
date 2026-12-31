extends SceneTree
## Turns the heads of a few figures and measures how far the node LOOK really turned: -- [FILE ...]
## The angles are laid beside those of KNOWN, taken when all heads were right to the eye; other files are only told.

const NEAR := 0.015                # radians a value may differ: they are kept with two places
## file -> what the head did for each of the three turns: down, side
const KNOWN := {
	"1083": [[0.00, 0.47], [0.19, 0.03], [0.19, 0.47]],
	"1084": [[-0.01, 0.46], [0.19, 0.03], [0.18, 0.47]],
	"1086": [[0.00, 0.47], [0.19, 0.02], [0.19, 0.46]],
	"1100": [[0.00, 0.47], [0.19, 0.03], [0.19, 0.47]],
	"1200": [[0.00, 0.47], [0.19, 0.03], [0.19, 0.47]],
	"1300": [[-0.02, 0.17], [0.19, 0.02], [0.17, 0.21]],
	"1390": [[0.03, 0.44], [0.19, 0.04], [0.22, 0.42]],
}


## Asks for three turns (down, side; radians) and prints what the head did.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var files := Array(OS.get_cmdline_user_args())
	if not files:
		files = ["1083", "1084", "1086", "1100", "1200", "1300", "1390", "1600"]
	var wrong := 0
	var judged := 0
	for file: String in files:
		if not FileAccess.file_exists(data.path_join("moves/%s.json" % file)):
			continue
		var a := PortActor.new()
		a.moves = PortMoves.open(data, file)
		a.face = PortFace.open(data, file, a.moves, null)
		if not a.face:
			print(file, ": no head")
			wrong += int(file in KNOWN)
			continue
		a.usual(1)
		a.note()
		var n := a.moves.numbered("LOOK")
		var before := a._is[n].basis.orthonormalized()
		var got := []
		var said := "%s neck %s about_z %d:" % [file, a.face._of["neck"].map(func(x: float) -> float: return snappedf(x, 0.01)), a.face._of["about_z"]]
		for to: Vector2 in [Vector2(0, 0.5), Vector2(0.2, 0), Vector2(0.2, 0.5)]:
			a.face.turn(to, true)
			for i in 20:
				a.note()
			var turned := a._is[n].basis.orthonormalized() * before.inverse()
			# a point straight ahead of him, 1 m away: where does it go? Headings: 0 = +z of the game = -z here
			var f := turned * Vector3(0, 0, -1)
			got.append([atan2(-f.y, Vector2(f.x, f.z).length()), atan2(f.x, -f.z)])
			said += "  asked down %.2f side %.2f: got down %.2f side %.2f" % [to.x, to.y, atan2(-f.y, Vector2(f.x, f.z).length()), atan2(f.x, -f.z)]
		print(said)
		if file in KNOWN:
			judged += 1
			for i in 3:
				for k in 2:
					if absf(got[i][k] - KNOWN[file][i][k]) > NEAR:
						wrong += 1
						print("WRONG  %s, turn %d, %s: %.3f, should be %.2f" % [file, i + 1, ["down", "side"][k], got[i][k], KNOWN[file][i][k]])
	print(preload("res://port/verdict.gd").line("head_check", judged, wrong, "heads judged"))
	quit()
