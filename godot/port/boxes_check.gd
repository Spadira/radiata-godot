extends SceneTree
## Do two figures touch, and where do missiles begin: the box tests of shape_tree.gd against the original's sums written out number by number, the guard, floor and offset of
## missile_names.gd and missiles.gd, the poses of missile_shapes.gd, and the jerk of somebody who struggles (sway.gd).
## godot --headless -s port/boxes_check.gd       PORT_MISSILES=file tries another missiles.json

const PAIRS := 20000               # pairs of shapes by chance for each kind
const FAR := 300                   # cm the guarded rows keep from a place

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
var wrong := 0                     # faults found
var chance := RandomNumberGenerator.new()


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## All of it.
func _run() -> void:
	chance.seed = 542
	_boxes()
	_balls()
	_sways()
	_names()
	_beside()
	_poses()
	print("boxes_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line; what is not as it should be counts as a fault.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good := str(got) == str(should)
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## A part turned anyhow, up to `far` metres from the middle on each axis. sized: with a size of its own for each axis.
func _anyhow(far: float, sized: bool) -> Transform3D:
	var t := Transform3D(Basis.from_euler(Vector3(chance.randf_range(-PI, PI), chance.randf_range(-PI, PI), chance.randf_range(-PI, PI))), Vector3(chance.randf_range(-far, far), chance.randf_range(-far, far), chance.randf_range(-far, far)))
	return t.scaled_local(Vector3(chance.randf_range(0.3, 3), chance.randf_range(0.3, 3), chance.randf_range(0.3, 3))) if sized else t


## Half sides by chance, cm.
func _half() -> Vector3:
	return Vector3(chance.randf_range(10, 120), chance.randf_range(10, 120), chance.randf_range(10, 120))


## Box_HitsBox once more, number by number: r is every axis of a times every axis of b, and each of the 15 directions stands for itself. slip: with the original's wrong number.
func _written_out(a: Transform3D, p: Vector3, b: Transform3D, q: Vector3, slip: bool) -> bool:
	var way := b.origin - a.origin
	p *= PortShapeTree.widest(a) * 0.01
	q *= PortShapeTree.widest(b) * 0.01
	var r := []
	for i in 3:
		r.append([a.basis[i].dot(b.basis[0]), a.basis[i].dot(b.basis[1]), a.basis[i].dot(b.basis[2])])
	var t := [a.basis[0].dot(way), a.basis[1].dot(way), a.basis[2].dot(way)]
	for i in 3:
		if absf(t[i]) > p[i] + q[0] * absf(r[i][0]) + q[1] * absf(r[i][1]) + q[2] * absf(r[i][2]):
			return false
		if absf(b.basis[i].dot(way)) > q[i] + p[0] * absf(r[0][i]) + p[1] * absf(r[1][i]) + p[2] * absf(r[2][i]):
			return false
	for i in 3:
		var k := (i + 1) % 3
		var l := (i + 2) % 3
		for j in 3:
			var m := (j + 1) % 3
			var n := (j + 2) % 3
			var wide: float = p[k] * absf(r[l][j]) + p[l] * absf(r[k][j]) + q[m] * absf(r[i][n]) + q[n] * absf(r[1 if slip and i == 0 and j == 0 else i][m])
			if absf(t[l] * r[k][j] - t[k] * r[l][j]) > wide:
				return false
	return true


## Two boxes: known pairs, many by chance, and how long one test takes.
func _boxes() -> void:
	var one := Vector3.ONE * 100
	var a := Transform3D.IDENTITY
	for x: Array in [[1.999, true], [2.0, true], [2.0005, false], [2.0015, false]]:
		tell("two upright cubes of 2 m, middles %s m apart" % x[0], PortShapeTree.touches(a, one, false, Vector3.ZERO, Transform3D(Basis.IDENTITY, Vector3(x[0], 0, 0)), one, false, Vector3.ZERO), x[1])
	var b := Transform3D(Basis(Vector3.UP, 0.199372), Vector3(1.20021, 0, 1.927667))
	tell("one of them turned, corner in the other, both orders", [PortShapeTree.touches(a, one, false, Vector3.ZERO, b, one, false, Vector3.ZERO), PortShapeTree.touches(b, one, false, Vector3.ZERO, a, one, false, Vector3.ZERO)], [true, true])
	for sized: bool in [false, true]:
		var other := 0                                   # answers unlike the original's
		var touching := 0
		var slips := 0                                   # that touch, but the original's wrong number says no
		var pairs := []
		for i in PAIRS:
			pairs.append([_anyhow(1, sized), _half(), _anyhow(1, sized), _half()])
		var since := Time.get_ticks_usec()
		var said := pairs.map(func(x: Array) -> bool: return PortShapeTree.touches(x[0], x[1], false, Vector3.ZERO, x[2], x[3], false, Vector3.ZERO))
		var took := Time.get_ticks_usec() - since
		for i in PAIRS:
			var x: Array = pairs[i]
			var hit := _written_out(x[0], x[1], x[2], x[3], true)
			other += int(said[i] != hit)
			touching += int(hit)
			slips += int(not hit and _written_out(x[0], x[1], x[2], x[3], false))
		print("       %d pairs, %d touch, %d more would without the original's wrong number; %.2f us each" % [PAIRS, touching, slips, float(took) / PAIRS])
		tell("boxes %s: answers unlike the original's" % ("with sizes" if sized else "by chance"), other, 0)


## A box and a ball: Box_HitsBall number by number, in both orders.
func _balls() -> void:
	for sized: bool in [false, true]:
		var other := 0
		var touching := 0
		var took := 0
		for i in PAIRS:
			var box := _anyhow(1.5, sized)
			var half := _half()
			var ball := _anyhow(1.5, sized)
			var radius := chance.randf_range(10, 120)
			var since := Time.get_ticks_usec()
			var said := PortShapeTree.touches(box, half, false, Vector3.ZERO, ball, Vector3.ONE * radius, true, Vector3.ZERO)
			took += Time.get_ticks_usec() - since
			var into := box.basis.inverse()
			var place := into * (ball.origin - box.origin) * 100
			var beyond := 0.0
			var most := 0.0
			for k in 3:
				beyond += pow(maxf(absf(place[k]) - half[k] * PortShapeTree.widest(box), 0), 2)
				most = maxf(most, into.x[k] ** 2 + into.y[k] ** 2 + into.z[k] ** 2)
			var hit := beyond <= pow(radius * PortShapeTree.widest(ball), 2) * sqrt(most)
			other += int(said != hit) + int(PortShapeTree.touches(ball, Vector3.ONE * radius, true, Vector3.ZERO, box, half, false, Vector3.ZERO) != hit)
			touching += int(hit)
		print("       %d pairs, %d touch; %.2f us each" % [PAIRS, touching, float(took) / PAIRS])
		tell("box and ball %s: answers unlike the original's" % ("with sizes" if sized else "by chance"), other, 0)
	var gone := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	tell("a box shrunk to nothing, a ball in the same place", PortShapeTree.touches(gone, Vector3.ONE * 50, false, Vector3.ZERO, Transform3D.IDENTITY, Vector3.ONE * 50, true, Vector3.ZERO), false)


## The jerk of who works to get free: which parts go where, cm. A figure of four parts: feet, body, a hand on the body, and something beside it.
func _sways() -> void:
	for anew: bool in [false, true]:
		for rounds: float in [1.0, 2.0]:
			var a := PortActor.new()
			var m := PortMoves.empty()
			m.parent = PackedInt32Array([-1, 0, 1, 0])
			m._line_up()
			m._numbers = {"Bip01": 1}
			m.place.assign([Vector3.ZERO, Vector3(5, -90, 0), Vector3(30, 0, 0), Vector3(9, 0, 0)])
			m.turn.assign([Quaternion.IDENTITY, Quaternion.IDENTITY, Quaternion.IDENTITY, Quaternion.IDENTITY])
			m.size.assign([Vector3.ONE, Vector3.ONE, Vector3.ONE, Vector3.ONE])
			a.moves = m
			a.heading = 0.5
			var before := m.matrices(Vector3.ZERO, 0.5)
			var s := PortSway.new()
			s.work(1.0)
			var row := []
			var should := []
			var sum := 0.0
			var strange := 0                             # parts that went anywhere else
			for i in range(1, 6 / int(rounds) + 1):
				var left := 6 - i * rounds
				var step := 4 * sin(TAU / 6 * left) if left else -sum
				sum = sum + step if left else 0.0
				if anew:
					m.place[1] = Vector3(5, -90, 0)
				a._is = m.matrices(Vector3.ZERO, 0.5)
				s.picture(rounds)
				s.move(a)
				var off := before[1].basis.orthonormalized().inverse() * (a._is[1].origin - before[1].origin) * 100
				row.append(snappedf(off.x, 0.01) + 0.0)
				should.append(snappedf(step if anew else sum, 0.01) + 0.0)
				strange += int(absf(off.y) + absf(off.z) > 0.001) + int(not (a._is[2].origin - before[2].origin).is_equal_approx(a._is[1].origin - before[1].origin))
				strange += int(a._is[0] != before[0]) + int(a._is[3] != before[3])
			tell("he jerks, %d pictures a second, %s: cm to his side" % [60 / int(rounds), "the movement sets the body in each" if anew else "it lies still"], row, should)
			tell("   parts that go elsewhere", strange, 0)
			var fight := PortFight.new(ProjectSettings.globalize_path("res://").path_join("../data"))
			var f := PortFight.Fighter.new()
			f.actor = PortFighter.new()
			f.actor.moves = m
			f.actor.heading = 0.5
			m.place[1] = Vector3(5, -90, 0)
			fight._stands(f)
			var still: Vector3 = f.actor._is[1].origin
			fight.led = f
			fight.sway.work(1.0)
			fight.sway.picture(rounds)
			fight._stands(f)                             # what strikes behind this sees him so
			tell("   he has jerked before the next one is asked", snappedf(still.distance_to(f.actor._is[1].origin) * 100, 0.01), snappedf(absf(4 * sin(TAU / 6 * (6 - rounds))), 0.01))


## A room of one closed triangle, a sender with a row that keeps away from place 150: how near is near, does the height count, and what if the room has no such place.
func _names() -> void:
	var closed := {layer = 0, off = 0, number = 0, bytes = 0, box = [-1000, 0, -1000, 1000, 0, 1000], tri = [[-1000, 0, -1000, 1000, 0, -1000, 0, 0, 1000]], no = [0x80], walls = []}
	var fight := PortFight.new(data)
	fight._ground = PortGround.open({spots = {"150": [0, 0, 0, 0]}, floor = [closed]})
	var by := PortFighter.new()
	by.ground = fight._ground
	for x: Array in [["exactly at the edge", Vector3(FAR, 0, 0), [150, FAR], false], ["a little farther", Vector3(FAR + 0.1, 0, 0), [150, FAR], true],
			["high above it, height not counted", Vector3(200, -300, 0), [150, FAR], false], ["high above it, height counted", Vector3(200, -300, 0), [150, FAR, 1], true],
			["near it, height counted", Vector3(200, -200, 0), [150, FAR, 1], false], ["a place the room does not have", Vector3(10, 0, 0), [240, FAR], true]]:
		by.at = x[1]
		tell("sent: " + x[0], PortMissileNames.holds(by, {unless = x[2]}, fight), x[3])
	tell("floor nobody may walk on", PortMissileNames.floor_at(by, Vector3(1, -10, 1)), 0.0)
	tell("floor where there is none", PortMissileNames.floor_at(by, Vector3(5000, -10, 1)), -10.0)
	fight.free()
	var sent: Dictionary = PortKnown.json(PortKnown.tried(data.path_join("battle/missiles.json")))["sent"]
	for x: Array in [["1244_3_1", 0], ["1348_3_1", 5]]:
		var rows: Array = sent[x[0]]["28"].filter(func(r: Dictionary) -> bool: return r.has("unless"))
		tell("%s: rows that keep away from a place" % x[0], rows.size(), 5)
		tell("   of them count the height", rows.filter(func(r: Dictionary) -> bool: return r["unless"].size() > 2 and r["unless"][2]).size(), x[1])


## An offset in the axes of a part that is twice as large.
func _beside() -> void:
	var who := PortFighter.new()
	who.moves = PortMoves.empty()
	who.moves._numbers = {"hand": 0}
	who._is = [Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3.ONE * 2), Vector3(1, 2, 3))]
	var all := PortMissiles.new()
	var off := all._beside(who, "hand", Vector3(0, -7, 40), true) - all._node_of(who, "hand")
	tell("7 up and 40 ahead of a part twice as large: cm away", snappedf(off.length(), 0.01), snappedf(2 * Vector3(0, 7, 40).length(), 0.01))
	tell("   of that up", snappedf(-off.y, 0.01), 14.0)
	all.free()


## One figure without a movement running, asked for before and after others of its kind have moved; and one that has moved itself.
func _poses() -> void:
	var figures: Dictionary = PortKnown.json(PortKnown.tried(data.path_join("battle/missiles.json")))["figures"]
	PortMissileShapes.read(data)
	var files := {}
	var other := []
	var follows := 0                                     # that keep the pose their own movement has left
	var asked := 0
	for id: String in figures:
		var f: Dictionary = figures[id]
		if f["file"] is String or not f.get("balls") or files.has(int(f["file"])):
			continue
		var file := int(f["file"])
		var m := PortMissileShapes._moves_of(data, file)
		if not m or not m.moves or m.has(0):
			continue
		files[file] = true
		var at_first := PortMissileShapes.at(data, file, f["balls"], 0, 0)
		var strange := false
		for n: int in m.moves:
			var moved := PortMissileShapes.at(data, file, f["balls"], n, 10)
			strange = strange or PortMissileShapes.at(data, file, f["balls"], 0, n + 1) != at_first
			asked += 1
			follows += int(PortMissileShapes.at(data, file, f["balls"], 0, 0, [[n, 10]]) == moved)
		if strange:
			other.append(file)
	tell("figures of missiles that stand differently after others have moved, of %d" % files.size(), other.size(), 0)
	tell("figures that keep the pose of their own last movement, of %d" % asked, follows, asked)
