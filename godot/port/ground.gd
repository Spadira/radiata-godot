class_name PortGround
extends RefCounted
## The floor of a room and a step on it: Floor_Height and Floor_Move of the game (walking.md of radiata-decomp).

const START := 28.0                # looks from this far above the feet
const FEW := 6                     # triangles that are simply all looked at
const NONE: Array = []  # for a square without triangles
const UP := 250.0                  # ground above that is still found, from there

var _loaded := false  # even an empty floor plan differs from no plan
var pieces: Array = []  # of the floor: layer, switched off or not, number, box around it, triangles, walls
var spots := {}                    # numbered places: x y z angle
var tilts := {}                    # those that are not level: [angle round x, round z], degrees (place_tilts.json)
var y := 0.0                       # what under() found
var word := -1                     # the ground's number, -1 = none
var piece := -1  # which piece of the floor that was
var event := 0  # number of the floor script there
var camera := 0  # number of the camera's rail there
var face := -1                     # the triangle _hit() found
var _areas: Array = []             # the pieces of layers 1 and 3
var _areas_known := false          # have they been picked out?
var _stands := -1                  # and the one of the ground that under() chose
var _moving: Array = []            # the pieces that hang on a part of the room that can move; their shift is how far they are from where the file has them (cm)


## From walk.json of a room (tools/export_walk.py): four layers of pieces (0 ground, 1 events, 2 camera, 3 zones), their triangles and walls.
static func open(info: Dictionary) -> PortGround:
	var g := PortGround.new()
	g._loaded = true
	g.spots = info["spots"]
	for p: Dictionary in info["floor"]:
		var tri: Array[PackedFloat32Array] = []
		for t: Array in p["tri"]:
			tri.append(PackedFloat32Array(t))
		var walls: Array[PackedFloat32Array] = []
		for w: Array in p["walls"]:
			walls.append(PackedFloat32Array(w))
		g.pieces.append({shift = Vector3.ZERO, layer = int(p["layer"]), off = int(p["off"]), number = int(p["number"]), bytes = int(p["bytes"]), box = PackedFloat32Array(p["box"]), tri = tri, no = PackedInt32Array(p["no"]), walls = walls})
	return g


## Where one comes in by way n: [place, heading], or [] if the room has no such place.
func entry(n: int) -> Array:
	var s: Array = spots.get(str(n), [])
	return [Vector3(s[0], s[1], s[2]), deg_to_rad(s[3])] if s else []


## How place n is tilted round x and z, radians; nearly all are level (the other two angles of Room_GetPlace).
func tilt(n: int) -> Vector3:
	var t: Array = tilts.get(str(n), [])
	return Vector3(deg_to_rad(t[0]), 0, deg_to_rad(t[1])) if t else Vector3.ZERO


## The middle of the largest triangle with this door's number; for tests. Some are only a line at the edge: nobody can stand there.
func at_door(n: int) -> Vector3:
	var most := 1.0
	var best := Vector3.INF
	for p: Dictionary in pieces:
		if p.layer == 0 and not p.off:
			for i in p.tri.size():
				if p.no[i] >> 16 & 255 == n and not p.no[i] & 0x80:
					var t: PackedFloat32Array = p.tri[i]
					var wide := absf((t[3] - t[0]) * (t[8] - t[2]) - (t[6] - t[0]) * (t[5] - t[2]))
					if wide > most:
						most = wide
						best = p.shift + Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
	return best


## What lies under a place.
func under(at: Vector3) -> void:
	var from := at.y - START
	var best := INF
	var top := INF
	y = at.y                                             # without ground the height asked with is the answer (Floor_Height 00273000)
	word = -1
	piece = -1
	_stands = -1
	event = 0
	camera = 0
	for i in pieces.size():
		var p: Dictionary = pieces[i]
		var b: PackedFloat32Array = p.box
		if p.off or at.x < b[0] + p.shift.x or at.x > b[3] + p.shift.x or at.z < b[2] + p.shift.z or at.z > b[5] + p.shift.z:
			continue
		var hit := _hit(p, at.x - p.shift.x, at.z - p.shift.z)
		if not hit:
			continue
		var h: float = hit[0] + p.shift.y
		var d := h - from
		match p.layer:
			0:
				if d < -UP or best != INF and (best < 0 and best >= d or best >= 0 and (d <= 0 or best <= d)):
					continue
				best = d
				y = h
				word = hit[1]
				piece = i
				_stands = face
			1:
				if absf(d - START) <= 50:
					for k in 3:
						if p.bytes >> k & 1:
							event |= int(hit[1]) & 255 << 8 * k
			2:
				if from < h and h < top:
					top = h
					camera = hit[1]
			3:  # Floor_Height writes a zone over the event word in piece order.
				if absf(d - START) <= 50:
					event = hit[1]


## The numbers of the scripts of the floor at a place, a byte each, 0 = none; what under() gives as event, without looking for the ground.
func areas(at: Vector3) -> int:
	var found := 0
	if not _areas_known:
		_areas_known = true
		_areas = pieces.filter(func(p: Dictionary) -> bool: return p.layer == 1 or p.layer == 3)
	for p: Dictionary in _areas:
		var b: PackedFloat32Array = p.box
		var s: Vector3 = p.shift
		if p.off or at.x < b[0] + s.x or at.x > b[3] + s.x or at.z < b[2] + s.z or at.z > b[5] + s.z:
			continue
		var hit := _hit(p, at.x - s.x, at.z - s.z)
		if hit and absf(hit[0] + s.y - at.y) <= 50:
			if p.layer == 3:
				found = hit[1]
				continue
			for k in 3:
				if p.bytes >> k & 1:
					found |= int(hit[1]) & 255 << 8 * k
	return found


## The ground's height under a foot, INF = none. spot = [piece, triangle] of the last time: as long as the foot is still over it nothing is searched.
func below(at: Vector3, spot: PackedInt32Array) -> float:
	if spot[0] >= 0 and not pieces[spot[0]].off and not _moving:
		var t: PackedFloat32Array = pieces[spot[0]].tri[spot[1]]
		var a := (t[3] - t[0]) * (at.z - t[2]) - (t[5] - t[2]) * (at.x - t[0])
		var b := (t[6] - t[3]) * (at.z - t[5]) - (t[8] - t[5]) * (at.x - t[3])
		var c := (t[0] - t[6]) * (at.z - t[8]) - (t[2] - t[8]) * (at.x - t[6])
		if a >= 0 and b >= 0 and c >= 0 or a <= 0 and b <= 0 and c <= 0:
			var n := Vector3(t[3] - t[0], t[4] - t[1], t[5] - t[2]).cross(Vector3(t[6] - t[0], t[7] - t[1], t[8] - t[2]))
			return t[1] if absf(n.y) < 1e-9 else t[1] - (n.x * (at.x - t[0]) + n.z * (at.z - t[2])) / n.y
	under(at)
	spot[0] = piece
	if piece < 0:
		return INF
	spot[1] = _stands
	return y


## The triangles of a piece by squares of the floor, so that only few are looked at: made when it is stood over for the first time.
static func _squares(p: Dictionary) -> Dictionary:
	var few: int = p.tri.size()
	var wide := maxf(maxf(p.box[3] - p.box[0], p.box[5] - p.box[2]) / clampf(sqrt(few), 1, 32), 50.0)
	var all := {wide = wide}
	if few <= FEW:
		return all
	var everywhere := []                                 # without any size: the test below may take one of these far off
	for i in few:
		var t: PackedFloat32Array = p.tri[i]
		if absf((t[3] - t[0]) * (t[8] - t[2]) - (t[5] - t[2]) * (t[6] - t[0])) < 0.01:
			everywhere.append(i)
	for x in range(floori(p.box[0] / wide), floori(p.box[3] / wide) + 1) if everywhere else []:
		for z in range(floori(p.box[2] / wide), floori(p.box[5] / wide) + 1):
			all[Vector2i(x, z)] = PackedInt32Array(everywhere)
	for i in few:
		if i in everywhere:
			continue
		var t: PackedFloat32Array = p.tri[i]
		for x in range(floori(minf(t[0], minf(t[3], t[6])) / wide), floori(maxf(t[0], maxf(t[3], t[6])) / wide) + 1):
			for z in range(floori(minf(t[2], minf(t[5], t[8])) / wide), floori(maxf(t[2], maxf(t[5], t[8])) / wide) + 1):
				var at := Vector2i(x, z)
				var these: PackedInt32Array = all.get(at, PackedInt32Array())
				these.append(i)
				all[at] = these
	if everywhere:
		for at: Variant in all:
			if at is Vector2i:
				all[at].sort()
	return all


## The triangle of this piece that lies over or under x, z: its height and number, or [] (Floor_HitPiece). A triangle counts only the way round the file means it.
func _hit(p: Dictionary, x: float, z: float) -> Array:
	if not p.has("squares"):
		p.squares = _squares(p)
	var here: Variant = p.tri.size() if p.tri.size() <= FEW else p.squares.get(Vector2i(floori(x / p.squares.wide), floori(z / p.squares.wide)), NONE)
	for i: int in here:
		var t: PackedFloat32Array = p.tri[i]
		var a := (t[3] - t[0]) * (z - t[2]) - (t[5] - t[2]) * (x - t[0])
		var b := (t[6] - t[3]) * (z - t[5]) - (t[8] - t[5]) * (x - t[3])
		var c := (t[0] - t[6]) * (z - t[8]) - (t[2] - t[8]) * (x - t[6])
		if a < 0 or b < 0 or c < 0:
			continue
		face = i
		if p.layer:
			return [(minf(t[1], minf(t[4], t[7])) + maxf(t[1], maxf(t[4], t[7]))) / 2, p.no[i]]
		var n := Vector3(t[3] - t[0], t[4] - t[1], t[5] - t[2]).cross(Vector3(t[6] - t[0], t[7] - t[1], t[8] - t[2]))
		return [t[1] if absf(n.y) < 1e-9 else t[1] - (n.x * (x - t[0]) + n.z * (z - t[2])) / n.y, p.no[i]]
	return []


## The way straight down on the triangle under() chose, x and z; zero = level.
func downhill() -> Vector2:
	if piece < 0 or _stands < 0:
		return Vector2.ZERO
	var n := slope()
	return Vector2(n.x, n.z)


## Which way that triangle faces, up (y grows downwards).
func slope() -> Vector3:
	if piece < 0 or _stands < 0:
		return Vector3.UP * -1
	var t: PackedFloat32Array = pieces[piece].tri[_stands]
	var n := Vector3(t[3] - t[0], t[4] - t[1], t[5] - t[2]).cross(Vector3(t[6] - t[0], t[7] - t[1], t[8] - t[2]))
	return (n if n.y < 0 else -n).normalized()


## How somebody lies or leans on ground with this normal who looks this way: the angles round x, y and z that PortMoves.matrices takes, y as a heading.
static func lying(normal: Vector3, heading: float) -> Vector3:
	var up := Vector3(normal.x, -normal.y, -normal.z)
	if up.y > 0.99999:
		return Vector3(0, heading, 0)
	var own := (Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, -heading)).get_euler()
	return Vector3(own.x, -own.y, own.z)


## How high the water stands over the ground that under() found: that of the part of the room its piece hangs on, INF = it hangs on none (Steps_SurfaceHeight).
func surface() -> float:
	return pieces[piece].get("surface", INF) if piece >= 0 else INF


## Which pieces hang on parts of the room that can move (Floor_FastenToRoom). tree: nodes of the room, [name, the one it hangs on]; rest: name -> matrix as the
## room's file has it, for which the corners were written down.
func fasten(tree: Array, motion: PortMotion, rest: Dictionary) -> void:
	_moving = []
	const LAYERS := ["RLF_Normal", "RLF_Event", "RLF_Camera", "RLF_Zone"]
	for i in tree.size():
		if str(tree[i][0]).begins_with("RLF_Normal") and int(tree[i][1]) > 0:      # hangs on something: that is the water over it
			for p: Dictionary in pieces:
				if p.layer == 0 and str(tree[i][0]).begins_with("RLF_Normal%02d" % p.number) and not p.has("surface"):
					var over := int(tree[i][1])
					var m: Array = rest.get(tree[over][0], [])
					if motion.parts.has(over):
						p.surface = motion.parts[over].world.origin.y
					elif m:
						p.surface = float(m[7])
		if not motion.parts.has(i) or not str(tree[i][0]).begins_with("RLF_"):
			continue
		for p: Dictionary in pieces:
			if p.layer < 4 and not p.has("node") and str(tree[i][0]).begins_with("%s%02d" % [LAYERS[p.layer], p.number]):
				var k := i
				while k >= 0:
					if motion.parts.has(k) and motion.parts[k].tracks.any(func(t: Array) -> bool: return t[0] == "place" and t[2].times.size() > 1):
						p.node = i
						var m: Array = rest.get(tree[i][0], [])
						p.from = Vector3(m[3], m[7], m[11]) if m else motion.parts[i].world.origin
						_moving.append(p)
						break
					k = int(tree[k][1])


## They go with the place of their part, not with its turn (Floor_HitPiece).
func follow(motion: PortMotion) -> void:
	for p: Dictionary in _moving:
		p.shift = motion.parts[p.node].world.origin - p.from


## Has this room any floor that can move? Then heights under people who stand still must be asked anew, too.
func moves() -> bool:
	return not _moving.is_empty()


## Is the ground under() found open to Jack?
func _open() -> bool:
	return word >= 0 and not word & 0x80


## A step: [where he ends, did he move]. Slides along what is in the way.
func move(from: Vector3, to: Vector3, on: int) -> Array:
	under(to)
	if not _loaded and pieces.is_empty():  # Floor_Move (00272880) accepts the destination without a floor plan.
		word = 0
		return [to, true]
	if _open():
		return [Vector3(to.x, y, to.z), true]
	var w := _wall(on, from, to)
	if not w and piece != on:
		w = _wall(piece, from, to)
	if w:
		var a := atan2(to.z - from.z, to.x - from.x)
		var b := atan2(w[3] - w[1], w[2] - w[0])
		var d := wrapf(b - a, -PI, PI)
		if not (absf(d) > 1.2217305 and absf(d) < 1.9198622):       # not straight against it
			if absf(d) > PI / 2:
				b += PI
				d = wrapf(b - a, -PI, PI)
			b += 0.15 if d > 0 else -0.15                           # a little away from the wall
			var left := Vector2(w[4] - to.x, w[5] - to.z).length()
			var out := Vector3(w[4] + left * cos(b), from.y, w[5] + left * sin(b))
			under(out)
			if _open():
				return [Vector3(out.x, y, out.z), true]
	under(from)
	return [Vector3(from.x, y, from.z), false]


## Whether somebody who stands there cannot take a single step in any direction: on closed ground, or behind a wall. People in the way do not count.
func shut_in(from: Vector3) -> bool:
	under(from)
	var on := piece
	for i in 16:
		for far: float in [4.0, 12.0]:                   # a slow and a fast step of 1/60 s (cm)
			if move(from, from + Vector3(sin(i * TAU / 16), 0, cos(i * TAU / 16)) * far, on)[1]:
				under(from)
				return false
	under(from)
	return true


## The first wall of a piece that is crossed: x z x z of the wall, x z of the crossing.
func _wall(i: int, from: Vector3, to: Vector3) -> PackedFloat32Array:
	if i < 0 or i >= pieces.size():
		return PackedFloat32Array()
	var dx := to.x - from.x
	var dz := to.z - from.z
	var shift: Vector3 = pieces[i].shift
	if shift:
		var w := _first(i, from - shift, dx, dz)
		return PackedFloat32Array([w[0] + shift.x, w[1] + shift.z, w[2] + shift.x, w[3] + shift.z, w[4] + shift.x, w[5] + shift.z]) if w else w
	return _first(i, from, dx, dz)


## Like _wall, but of all walls crossed the one he comes to first (Floor_FindWall with "nearest").
func nearest_wall(i: int, from: Vector3, to: Vector3) -> PackedFloat32Array:
	if i < 0:
		return PackedFloat32Array()
	var s: Vector3 = pieces[i].shift
	var w := _first(i, from - s, to.x - from.x, to.z - from.z, true)
	return PackedFloat32Array([w[0] + s.x, w[1] + s.z, w[2] + s.x, w[3] + s.z, w[4] + s.x, w[5] + s.z]) if w else w


## Do two stretches cross? Not when one only touches the other with an end, nor when they are parallel (Line_MeetsLine 002a5660).
static func lines_meet(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var one := b - a
	var other := d - c
	return one.cross(c - a) * one.cross(d - a) < 0 and other.cross(a - c) * other.cross(b - c) < 0 and one.cross(other) != 0


## Does a stretch cross a circle? Not when it lies wholly inside (Line_MeetsCircle 002a54d0). The point is tried with a line whose direction the original mirrors instead
## of turning it: a stretch at exactly 45 degrees meets nothing.
static func meets_circle(from: Vector2, to: Vector2, middle: Vector2, radius: float) -> bool:
	var start := from
	var way := to - from
	var off := from - middle
	if off.length_squared() < radius * radius:           # it begins inside: looked at from its other end
		off = to - middle
		if off.length_squared() < radius * radius:
			return false
		start = to
		way = -way
	var a := way.length_squared()
	var b := 2 * way.dot(off)
	var under_root := b * b - 4 * a * (off.length_squared() - radius * radius)
	if a == 0 or under_root < 0:
		return false
	var at := start + way * ((-b - sqrt(under_root)) / (2 * a))
	var side := Vector2(way.y, way.x)
	return lines_meet(from, to, at + side, at - side)


## Is a wall between two places? on: the piece of floor the first one lies on; at another piece its walls count too, from there. Walls of other pieces do not (Body_WallBetween).
func parts(from: Vector3, to: Vector3, on: int) -> bool:
	if _wall(on, from, to):
		return true
	under(to)
	return piece != on and not _wall(piece, from, to).is_empty()


## The search itself, in the space of a piece that has not moved: the first wall in the order of the file, or the nearest one. Empty = none. Who only touches an end,
## or goes exactly through a corner, crosses nothing (Floor_FindWall 002b3430); closed ground, not the wall, keeps him from getting through there (Floor_Move 00272880).
func _first(i: int, from: Vector3, dx: float, dz: float, nearest := false) -> PackedFloat32Array:
	var best := PackedFloat32Array()
	var least := INF
	for w: PackedFloat32Array in pieces[i].walls:
		var ex := w[2] - w[0]
		var ez := w[3] - w[1]
		var d := dx * ez - dz * ex
		if d == 0:
			continue
		var t := ((w[0] - from.x) * ez - (w[1] - from.z) * ex) / d
		var u := ((w[0] - from.x) * dz - (w[1] - from.z) * dx) / d
		if t > 0 and t < 1 and u > 0 and u < 1:
			if t < least:
				least = t
				best = PackedFloat32Array([w[0], w[1], w[2], w[3], from.x + t * dx, from.z + t * dz])
			if not nearest:
				break
	return best
