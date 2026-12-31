extends "res://port/rooms_check.gd"
## From where the lamps for somebody's shadow are asked: from the mesh, not from the feet:  --headless -s port/shadow_place_check.gd
## Room 3be (Leopearl Apartments): at its door Jack's head is outside the cone of the lamp under the ceiling and his feet are inside; the original then gives him one lamp, the sun, with 0.8 (saved state).
## And the lamps that light every corner by itself: one spot each in 2a, 2b and 53 throws a shadow too, as dark as strength x r / (way to the ball round his mesh) says; the one of d9 always counts and throws none
## (seen in the original at the door of d9).
## A lamp that always counts has no end where its light does not fade (Lights_ForObject 001e55b0): that of 10 still counts beyond its reach, one of c4 that does not always count is out there.
## In a room with more than four lamps one weaker than its least value does not count (2a, spot 82, from 6 m on), alone it would; and a shadow fades with whoever throws it.


## Both places, then what the shadows do with them.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if await open("3be", 1, [], 12.5, 60):
		var jack: PortActor = field.jack
		var n: int = field.figure.casters.keys()[0]
		var mesh := jack.part_at(jack.moves.parent_of(n), jack.at)
		tell("his mesh is above his feet by (cm)", roundf(jack.at.y - mesh.y), 147.0)
		tell("lamps asked from the mesh", field.shadows.lamps_for(mesh).size(), 1)
		tell("how dark", snappedf(field.shadows.lamps_for(mesh)[0][2], 0.01), 0.8)
		tell("from the feet there would be more", field.shadows.lamps_for(jack.at).size() > 1, true)
	for of: Array in [["2a", 46, 300.0], ["2b", 7, 300.0], ["53", 13, 500.0], ["d9", 12, 300.0]]:
		if not await open(of[0], 1, [], 12.5, 60):
			continue
		var s := field.shadows
		var l: Dictionary = s._lamps.filter(func(x: Dictionary) -> bool: return int(x["node"]) == of[1])[0]
		var from := s._place(of[1], l["place"])
		var axis := (s._place(int(l["looks_at"]), l["target"]) - from).normalized() if l["target"] else Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()
		var its := func(middle: Vector3) -> Array:
			return s.lamps_for(middle, 1, NAN, middle, 115.0).filter(func(x: Array) -> bool: return x[1] and x[0].distance_to(from) < 1).map(func(x: Array) -> float: return snappedf(x[2], 0.01))
		var should := snappedf(minf(float(l["strength"]) * float(l["half"]) / (float(of[2]) - 115) * float(l["dark"]), 1), 0.01)
		tell("%s: its shadow %d cm before the lamp" % [of[0], of[2]], its.call(from + axis * float(of[2])), [] if of[0] == "d9" else [should])
		tell("%s: none behind it" % of[0], its.call(from - axis * 200), [])
		tell("%s: it gives smoke nothing" % of[0], s._chosen(from + axis * float(of[2]), 1).filter(func(x: Array) -> bool: return x[6] == of[1]).size(), 0)
	for of: Array in [["10", 7, true], ["c4", 65, false]]:   # 50 cm beyond where they end
		if not await open(of[0], 1, [], 12.5, 60):
			continue
		var s := field.shadows
		var l: Dictionary = s._lamps.filter(func(x: Dictionary) -> bool: return int(x["node"]) == of[1])[0]
		var from := s._place(of[1], l["place"])
		var axis := (s._place(int(l["looks_at"]), l["target"]) - from).normalized() if l["target"] else Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()
		var there := s._chosen(from + axis * (float(l["reach"]) + 50), 1).filter(func(x: Array) -> bool: return x[6] == of[1])
		tell("%s: lamp %d beyond its end" % [of[0], of[1]], there.map(func(x: Array) -> float: return snappedf(x[7], 0.0001)), [snappedf(s._strength(l), 0.0001)] if of[2] else [])
	if await open("2a", 1, [], 12.5, 60):
		var s := field.shadows
		var l: Dictionary = s._lamps.filter(func(x: Dictionary) -> bool: return int(x["node"]) == 82)[0]
		var from := s._place(82, l["place"])
		var axis := (s._place(int(l["looks_at"]), l["target"]) - from).normalized() if l["target"] else Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()
		for far: float in [100.0, 700.0]:
			var r := float(l["half"])                         # it fades the second way
			tell("2a: spot 82 at %d cm" % far, s._chosen(from + axis * far, 1).any(func(x: Array) -> bool: return x[6] == 82), s._strength(l) * r * r / (r * r + far * far) >= l["least"])
		var all := s._lamps
		s._lamps = [l]
		tell("2a: alone in the room it counts there too", s._chosen(from + axis * 700, 1).size(), 1)
		s._lamps = all
		var jack: PortActor = field.jack
		var body: MeshInstance3D = field.figure.casters.values()[0]
		for x: Array in [[0.25, 0], [0.0, 0], [1.0, 0], [0.25, PortPaint.OURS], [0.0, PortPaint.OURS], [1.0, PortPaint.OURS]]:      # by a script, and as the defeated go
			var much: float = x[0]
			jack.paint = PortPaint.of_moves(jack.moves) if not jack.paint else jack.paint
			jack.paint.set_out(PortPaint.OPACITY, x[1], [], Vector3.INF, Vector3(much, 0, 0), 0, false, false)
			jack.dye(field.figure)
			tell("opacity %d faded to %.2f: what is left of his shadow" % [x[1], much], [body.get_meta("pale", 1.0), body.get_meta("no_shadow", false)], [much, false])
	print("shadow_place_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
