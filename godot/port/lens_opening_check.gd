extends SceneTree
## The opening of the lens (command 59 of a scene, value 6): `--headless -s port/lens_opening_check.gd`
## Every opening that a scene on the disc orders is given to the camera of scenes; it has to lie between the two ends that the original keeps it in (Camera_SetCurve, Camera_Update).

const HEAD := 0x445645             # how every script begins, the three lower bytes
const OPENING := 0x59              # the command that sets one value of the camera
const BLUR := 0x5a                 # the command that turns the blur on

var wrong := 0                     # how many lines differ
var asked := 0                     # openings ordered in all
var small := {}                    # scenes that order less than the smallest one while the blur is on -> the least of them


## All scripts of all scenes, then what a value on its way does.
func _init() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../data/scripts/scenes")
	for file in DirAccess.get_files_at(folder):
		_find(JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(file))), file.get_basename(), "")
	print("%d openings ordered; less than %.1f with the blur on in %d scenes: %s" % [asked, PortShot.WIDEST, small.size(), small])
	tell("scenes that order less than the smallest opening", small.size(), 36)
	var shot := PortShot.new()
	shot.run(PortShot.LENS, 0, [[Vector3(0.09, 0, 0), 420]])      # 658:7: seven seconds from what it is to 0.09
	var least := INF
	for i in 420:
		shot.step(func(_who: int, _off: Vector3, _turns: bool) -> Vector3: return Vector3.INF)
		least = minf(least, shot.numbers[PortShot.LENS])
	tell("the least on a way to 0.09", least, 0.5)
	shot.run(PortShot.LENS, 0, [[Vector3(90, 0, 0), 0]])
	tell("90 at once", shot.numbers[PortShot.LENS], 44.0)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One comparison; says it when the two differ.
func tell(what: String, is_: Variant, should: Variant) -> void:
	var same: bool = is_equal_approx(is_, should)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["ok   " if same else "WRONG", what, is_, "" if same else ", should be %s" % should])


## Looks through what a file holds for lists that are scripts.
func _find(x: Variant, file: String, called: String) -> void:
	if x is Dictionary:
		for k: String in x:
			_find(x[k], file, k if not called else called)
	elif x is Array and x.size() > 3:
		if (x[0] is float or x[0] is int) and int(x[0]) & 0xffffff == HEAD:
			_play(x, "%s:%s" % [file, called])


## One script, command after command: each opening goes to a camera of its own.
func _play(w: Array, scene: String) -> void:
	var at := 3
	var blur := false
	var last := int(w[2]) if int(w[2]) > 3 and int(w[2]) <= w.size() else w.size()
	while at < last:
		var c := int(w[at])
		var op := c & 255
		var many := c >> 8 & 255 if op < 0xf0 else 0
		if op == BLUR:
			blur = c >> 16 & 1 == 1
		elif op == OPENING and c >> 20 & 15 == PortShot.LENS and not c >> 19 & 1:
			var want := PortScripts.real(int(w[at + 1]))
			var shot := PortShot.new()
			shot.run(PortShot.LENS, 0, [[Vector3(want, 0, 0), 0]])      # at once, also those few that take their time
			asked += 1
			var got: float = shot.numbers[PortShot.LENS]
			if not is_equal_approx(got, clampf(want, 0.5, 44)):
				tell("%s orders %.2f" % [scene, want], got, clampf(want, 0.5, 44))
			if blur and want < PortShot.WIDEST - 0.0001:
				small[scene] = minf(small.get(scene, INF), want)
		at += 1 + many
