extends SceneTree
## Bodies that are rectangles: a hundred thousand pairs by chance, compared with the separating axes, which know for sure whether two shapes touch.
## Counts where PortBodies says otherwise, and how often its way out does not lead out. The original leaves some of those, too (corners).
## godot --headless -s port/shapes_check.gd

const OTHERWISE := 25              # pairs of the 90,000 that may be judged otherwise: so many are with the rule of the original


## Do two shapes overlap? By the axes of their sides, and for a circle the line to the nearest point. Each: [middle, turn, round, radius or (half width, half depth)].
func _meet(a: Array, b: Array) -> bool:
	var axes: Array[Vector2] = []
	for s: Array in [a, b]:
		if s[2]:
			var o: Array = b if s == a else a
			var u := Vector2(cos(o[1]), -sin(o[1]))
			var v := Vector2(sin(o[1]), cos(o[1]))
			var d: Vector2 = s[0] - o[0]
			var near: Vector2 = o[0] + u * clampf(d.dot(u), -o[3].x, o[3].x) + v * clampf(d.dot(v), -o[3].y, o[3].y)
			return near.distance_to(s[0]) < s[3]
		axes.append(Vector2(cos(s[1]), -sin(s[1])))
		axes.append(Vector2(sin(s[1]), cos(s[1])))
	for x in axes:
		var half := 0.0
		for s: Array in [a, b]:
			half += absf(x.dot(Vector2(cos(s[1]), -sin(s[1])))) * s[3].x + absf(x.dot(Vector2(sin(s[1]), cos(s[1])))) * s[3].y
		if absf(x.dot(a[0] - b[0])) >= half:
			return false
	return true


## 30,000 pairs by chance for each combination of shapes: does PortBodies see a touch where _meet does, and are they apart after its push? Prints the counts.
func _init() -> void:
	var chance := RandomNumberGenerator.new()
	chance.seed = 7
	var all := 0
	for kinds in ["round into box", "box into round", "box into box"]:
		var wrong := 0
		var touched := 0
		var stays := 0
		var far := 0.0
		for i in 30000:
			var s := {}
			var pair := []
			for k in 2:
				var round_: bool = kinds == "round into box" and k == 0 or kinds == "box into round" and k == 1
				var w := chance.randf_range(20, 90)
				var d := chance.randf_range(20, 160)
				var shape := {"kind": 1 if round_ else 0, "wide": w, "deep": d, "radius": w if round_ else Vector2(w, d).length() + 4, "high": 100, "x": 0, "z": 0}
				pair.append([Vector2(chance.randf_range(-170, 170), chance.randf_range(-170, 170)) if k == 0 else Vector2.ZERO, chance.randf_range(-PI, PI), round_, w if round_ else Vector2(w, d), shape])
			var a: Array = pair[0]
			var b: Array = pair[1]
			var out := PortBodies._out(a[4], Vector3(a[0].x, 0, a[0].y), a[1], b[4], Vector3.ZERO, b[1])
			if (out != Vector3.ZERO) != _meet(a, b):
				wrong += 1
			if out:
				touched += 1
				far = maxf(far, out.length())
				a[0] += Vector2(out.x, out.z)
				if _meet(a, b):
					stays += 1
		all += wrong
		print("%s: %d touch, %d judged otherwise, %d not out after the push, farthest push %.0f cm" % [kinds, touched, wrong, stays, far])
	print("%s%d judged otherwise, at most %d may be; %d WRONG" % ["WRONG  " if all > OTHERWISE else "", all, OTHERWISE, int(all > OTHERWISE)])
	OS.kill(OS.get_process_id())
