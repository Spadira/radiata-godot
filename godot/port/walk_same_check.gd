extends SceneTree
## Jack's single step against the original's, line by line: -s port/walk_same_check.gd [-- ROOM ..]
## Body_StepRoom, Body_PushOut, Floor_Move, Floor_Height and Floor_FindWall are written out here once more as they stand in the original, without anything that makes them quick. In every room Jack is put
## on open ground, mostly right beside its borders, with none to three bodies near him, some of them between him and a wall, and takes a step in any direction at any pace; in half of them the pieces of the floor have moved. Both must end at the same place, on
## the same piece, and agree whether he falls. Wanted is one difference (1024): who touches somebody only after the walls have moved him stays at his own height.

const EACH := 160                  # steps in a room
const NEAR := 0.02                 # cm the two may lie apart: the original reckons with 32 bits, the port partly with 64

var wrong := 0
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var ground: PortGround             # the port's
var bodies: PortBodies             # shapes of everybody
var word := 0                      # what Floor_Height has left: number of the triangle and of the piece in the top byte,
var none := true                   # and whether there is no ground
var events := 0                    # numbers of the scripts of the floor
var chance := RandomNumberGenerator.new()


## Begins.
func _initialize() -> void:
	chance.seed = 11
	bodies = PortBodies.open(data)
	var asked := OS.get_cmdline_user_args()
	var rooms := asked if asked else DirAccess.get_directories_at(data.path_join("rooms"))
	var count := {steps = 0, walls = 0, slides = 0, people = 0, touches_again = 0, falls = 0, up = 0, inside = 0}
	var bad := []
	var kept := []                                       # differences of the wanted kind, cm
	var jack := PortJack.new()
	var kinds := bodies.shapes.keys().filter(func(k: int) -> bool: return k < 1000 and bodies.shapes[k].has("radius"))
	for id: String in rooms:
		var path := data.path_join("rooms/%s/walk.json" % id)
		if not FileAccess.file_exists(path):
			continue
		ground = PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(path)))
		var floors := ground.pieces.filter(func(p: Dictionary) -> bool: return p.layer == 0 and not p.off and p.tri.size() > 0)
		if not floors:
			continue
		for n in EACH:
			if n == EACH / 2:                                # half of the steps with every piece somewhere else, as lifts, bridges and mushrooms are while they move
				for p: Dictionary in ground.pieces:
					p.shift = Vector3(chance.randf_range(-40, 40), chance.randf_range(-60, 60), chance.randf_range(-40, 40))
			var from := _start(floors)
			if none or word & 0x80:
				continue
			var way := Vector3.FORWARD.rotated(Vector3.UP, chance.randf() * TAU) * chance.randf_range(0.5, 14)
			var others := []
			for k in chance.randi_range(-1, 3):
				var who: int = kinds[chance.randi() % kinds.size()]
				var far: float = bodies.shapes[who]["radius"] + bodies.shapes[1]["radius"] + chance.randf_range(-3, 14)
				others.append([who, from + (way.normalized() if k == 0 else Vector3.RIGHT.rotated(Vector3.UP, chance.randf() * TAU)).rotated(Vector3.UP, chance.randf_range(-1, 1)) * far, chance.randf() * TAU])
			var own := _step(from, way, word >> 24, others)
			count.steps += 1
			for k: String in own.what:
				count[k] += 1
			jack.at = from
			jack.falling = false
			jack.below = 0.0
			jack.wish_heading = atan2(way.x, way.z)
			jack.heading = jack.wish_heading
			jack._piece = own.on
			jack.ground = ground
			jack.aside = func(a: Vector3, b: Vector3, ask: bool) -> Vector3: return bodies.step(1, a, b, jack.heading, not ask, others)[0]
			jack._walk(Vector3(0, 0, way.length()))
			var off := Vector2(jack.at.x - own.at.x, jack.at.z - own.at.z).length()
			if "touches_again" in own.what and off < NEAR:
				kept.append(absf(jack.at.y - own.at.y))
				continue
			if off > NEAR or absf(jack.at.y - own.at.y) > NEAR or jack.falling != own.falls or jack._piece != own.piece and not own.falls:
				bad.append("%s: from %s by %s, %d others: %s falls %s piece %d, original %s falls %s piece %d %s" % [id, from, way, others.size(), jack.at, jack.falling, jack._piece, own.at, own.falls, own.piece, own.what])
	kept.sort()
	print("  ", count)
	print("  touched somebody after the walls: %d times, the original's height then differs by %.1f cm at most, in the middle %.2f" % [kept.size(), kept[-1] if kept else 0.0, kept[kept.size() / 2] if kept else 0.0])
	wrong = bad.size()
	for b: String in bad.slice(0, 12):
		print("WRONG  ", b)
	print("%s  %d steps end where the original's do, %d do not" % ["right" if not bad else "WRONG", count.steps - bad.size(), bad.size()])
	print(preload("res://port/verdict.gd").line("walk_same_check", count.steps, wrong, "steps"))
	OS.kill(OS.get_process_id())


## A place on open ground; three of four times close to a wall of its piece. Leaves word and none as Floor_Height does.
func _start(floors: Array) -> Vector3:
	var p: Dictionary = floors[chance.randi() % floors.size()]
	var at := Vector3.ZERO
	if p.walls.size() > 0 and chance.randf() < 0.75:
		var w: PackedFloat32Array = p.walls[chance.randi() % p.walls.size()]
		var t := chance.randf()
		at = Vector3(lerpf(w[0], w[2], t) + chance.randf_range(-9, 9), 0, lerpf(w[1], w[3], t) + chance.randf_range(-9, 9))
		at.y = (p.box[1] + p.box[4]) / 2
	else:
		var tri: PackedFloat32Array = p.tri[chance.randi() % p.tri.size()]
		var a := chance.randf()
		var b := chance.randf() * (1 - a)
		at = Vector3(tri[0], tri[1], tri[2]) * a + Vector3(tri[3], tri[4], tri[5]) * b + Vector3(tri[6], tri[7], tri[8]) * (1 - a - b)
	at += p.shift
	at.y = _height(at)
	if not none:                                         # standing there: the ground is asked again from its own height
		at.y = _height(at)
	return at


## Body_StepRoom for who has bits 0, 1, 2 and 100 (hex) of the body on, as Jack has. on: the piece he stood on.
func _step(from: Vector3, way: Vector3, on: int, others: Array) -> Dictionary:
	var what := []
	var off := way
	var heading := atan2(way.x, way.z)
	var s := not _touches(from, others, heading)
	if s:
		var pushed := _push(from, off, others, heading, true)
		if pushed[1] or pushed[0] != off:
			what.append("people")
		off = pushed[0]
	else:
		what.append("inside")
	var moved := _move(from, from + off, on, what)
	var out: Vector3 = moved[0]
	off.x = out.x - from.x
	off.z = out.z - from.z
	var d := out.y - from.y - off.y
	if d < 100.0:
		off.y += d
	else:
		what.append("falls")
	if d < -3:
		what.append("up")
	if s and moved[1]:
		var again := _push(from, off, others, heading, false)
		off = again[0]
		if again[1]:
			what.append("touches_again")
	return {at = from + off, falls = d >= 100.0, piece = word >> 24 if not none else -1, on = on, what = what}


## Does he touch anybody there?
func _touches(at: Vector3, others: Array, heading: float) -> bool:
	return _push(at, Vector3.ZERO, others, heading, false)[1]


## Body_PushOut: [the way as it is then, does he still touch somebody].
func _push(from: Vector3, way: Vector3, others: Array, heading: float, out: bool) -> Array:
	var c: Dictionary = bodies.shapes[1]
	var p := from + way
	for o: Array in others:
		var oc: Dictionary = bodies.shapes[o[0]]
		var q: Vector3 = o[1] + Vector3(oc["x"], 0, oc["z"]).rotated(Vector3.UP, o[2])
		var dx := p.x - q.x
		var dz := p.z - q.z
		var r: float = c["radius"] + oc["radius"]
		var d := dx * dx + dz * dz
		if not (d < r * r and p.y - c["high"] < q.y and not p.y <= q.y - oc["high"]):
			continue
		if int(oc["kind"]) == 1:
			if out:
				d = sqrt(d) if d > 0 else 1.0
				r += 0.2
				way.x = q.x + r * (dx / d) - from.x
				way.z = q.z + r * (dz / d) - from.z
				if not _push(from, way, others, heading, false)[1]:
					return [way, false]
		else:
			var e := PortBodies._out_of(c, Vector2(p.x, p.z), heading, oc, Vector2(q.x, q.z), o[2])      # Body_PushShapes, looked after by shapes_check
			if not e:
				continue
			if out:
				way.x += e.x
				way.z += e.y
				if not _push(from, way, others, heading, false)[1]:
					return [way, false]
		return [Vector3(0, way.y, 0), true]
	return [way, false]


## Floor_Move with bit 400 (hex), who slides, and without 100 and 200: [where he comes to, 1 or 0].
func _move(from: Vector3, to: Vector3, on: int, what: Array) -> Array:
	var y := _height(to)
	if not none and not word & 0x80:
		return [Vector3(to.x, y, to.z), true]
	what.append("walls")
	var under_end := word >> 24 & 255
	var r := _find_wall(from, to, on)
	if not r and on != under_end:
		r = _find_wall(from, to, under_end)
	if r:
		var a := atan2(to.z - from.z, to.x - from.x)
		var b := atan2(r[3] - r[1], r[2] - r[0])
		var d := _apart(a, b)
		if not (1.2217305 < absf(d) and absf(d) < 1.9198622):
			if not absf(d) <= 1.5707964:
				b += 3.1415927
				d = _apart(a, b)
			b += 0.15 if not d <= 0 else -0.15
			var left := sqrt((r[4] - to.x) * (r[4] - to.x) + (r[5] - to.z) * (r[5] - to.z))
			var out := Vector3(r[4] + left * cos(b), from.y, r[5] + left * sin(b))
			y = _height(out)
			if not none and not word & 0x80:
				what.append("slides")
				return [Vector3(out.x, y, out.z), true]
	y = _height(from)
	return [Vector3(from.x, y, from.z), false]


## From the first angle to the second, -PI to PI.
static func _apart(a: float, b: float) -> float:
	a = fposmod(a, TAU)
	b = fposmod(b, TAU)
	var d := b - a
	var s := true
	if d < 0:
		d = a - b
		s = false
	if d > PI:
		d = TAU - d
		s = not s
	return d if s else -d


## Floor_FindWall without "nearest": the first wall of the piece in the order of the file, x z x z and where it is crossed; [] = none.
func _find_wall(from: Vector3, to: Vector3, i: int) -> Array:
	if i >= ground.pieces.size():
		return []
	var p: Dictionary = ground.pieces[i]
	var a := Vector2(from.x - p.shift.x, from.z - p.shift.z)
	var b := Vector2(to.x - p.shift.x, to.z - p.shift.z)
	for w: PackedFloat32Array in p.walls:
		var c := Vector2(w[0], w[1])
		var way := b - a
		var along := Vector2(w[2], w[3]) - c
		var over := way.cross(along)
		if over == 0:
			continue
		# Floor_FindWall (002b3430) requires opposite sides in both tests.
		# Starting or ending exactly on a wall is not a crossing.
		var end := Vector2(w[2], w[3])
		if way.cross(c - a) * way.cross(end - a) < 0 and along.cross(a - c) * along.cross(b - c) < 0:
			var at := a + way * ((c - a).cross(along) / over)
			return [w[0] + p.shift.x, w[1] + p.shift.z, w[2] + p.shift.x, w[3] + p.shift.z, at.x + p.shift.x, at.y + p.shift.z]
	return []


## Floor_Height with Floor_HitPiece: every triangle of every piece is asked.
func _height(at: Vector3) -> float:
	var y := at.y - 28.0
	var best := at.y
	var nearest := 0.0
	var first := true
	word = 0
	none = true
	for i in ground.pieces.size():
		var p: Dictionary = ground.pieces[i]
		var x: float = at.x - p.shift.x
		var z: float = at.z - p.shift.z
		if p.layer or p.off or x < p.box[0] or z < p.box[2] or x > p.box[3] or z > p.box[5]:
			continue
		for k: int in p.tri.size():
			var t: PackedFloat32Array = p.tri[k]
			if (t[3] - t[0]) * (z - t[2]) - (t[5] - t[2]) * (x - t[0]) < 0 or (t[6] - t[3]) * (z - t[5]) - (t[8] - t[5]) * (x - t[3]) < 0 or (t[0] - t[6]) * (z - t[8]) - (t[2] - t[8]) * (x - t[6]) < 0:
				continue
			var n := Vector3(t[3] - t[0], t[4] - t[1], t[5] - t[2]).cross(Vector3(t[6] - t[0], t[7] - t[1], t[8] - t[2]))
			var r: float = (t[1] if absf(n.y) < 1e-9 else t[1] - (n.x * (x - t[0]) + n.z * (z - t[2])) / n.y) + p.shift.y
			if r < y - 250.0:
				break
			var d := r - y
			if not first:
				if nearest < 0:
					if not nearest < d:
						break
				elif d <= 0 or nearest <= d:
					break
			best = r
			first = false
			nearest = d
			word = int(p.no[k]) & 0xffffff | i << 24
			none = false
			break
	return best
