class_name PortSeenGround
extends RefCounted
## The seen ground of a room as a grid of heights, by which feet come down (Room_SurfaceHeight 00272ed0, GridGround_HeightAt 001d8ec0 of the game).
## In nearly all rooms it lies where one walks, and the floor serves instead (PortGround.below). data/seen_ground.json (tools/export_seen_ground.py) names those where it does not:
## a room without any grid has no steps, neither heard nor seen.

const NONE := 0x7fff               # a height that is not there

## One grid of heights and where it lies in the room.
class Grid:
	var place := Transform3D.IDENTITY      # in the room, as the game counts: cm, y down
	var back := Transform3D.IDENTITY       # from the room to the grid
	var step := Vector2.ONE        # size of a cell, x and z
	var many := Vector2i.ZERO      # how many heights across and down
	var box := Rect2()             # its borders, x and z
	var high := PackedInt32Array() # row after row

var grids: Array[Grid] = []
static var _all: Variant = null    # the file, null = not read


## The seen ground of a room; null = it lies where one walks. room: its number.
static func open(data: String, room: int) -> PortSeenGround:
	if _all == null:
		var path := data.path_join("seen_ground.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	if not _all is Dictionary or not _all.has("%x" % room):
		return null
	var s := PortSeenGround.new()
	for r: Dictionary in _all["%x" % room]:
		var g := Grid.new()
		var m: Array = r["place"]
		g.place = Transform3D(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]), Vector3(m[3], m[7], m[11]))
		g.back = g.place.affine_inverse()
		g.step = Vector2(r["step"][0], r["step"][1])
		g.many = Vector2i(r["many"][0], r["many"][1])
		var b: Array = r["box"]
		g.box = Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])
		g.high = PackedInt32Array(r["high"])
		s.grids.append(g)
	return s


## Height of the ground (cm, down) under a place, of the first grid that is no farther from it than `far` cm, up or down; INF = none.
func below(at: Vector3, far: float) -> float:
	for g in grids:
		var h := _height(g, at)
		if absf(at.y - h) < far:
			return h
	return INF


## Height of one grid at a place, INF = outside or a hole.
func _height(g: Grid, at: Vector3) -> float:
	var p := g.back * at
	var x := p.x - g.box.position.x
	var z := p.z - g.box.position.y
	if x < 0 or z < 0 or x >= g.box.size.x or z >= g.box.size.y:
		return INF
	var i := int(x / g.step.x)
	var j := int(z / g.step.y)
	var h := [_corner(g, i, j), _corner(g, i + 1, j), _corner(g, i, j + 1), _corner(g, i + 1, j + 1)]
	for k: Array in [[0, 1, 2], [1, 0, 3], [2, 0, 3], [3, 1, 2]]:      # a corner without a height takes that of a neighbour, one after the other
		if h[k[0]] == NONE:
			h[k[0]] = h[k[1]] if h[k[1]] != NONE else h[k[2]]
	if h.has(NONE):
		return INF
	var u := x / g.step.x - i
	var v := z / g.step.y - j
	return g.place.origin.y + g.place.basis.y.length() * lerpf(lerpf(h[0], h[1], u), lerpf(h[2], h[3], u), v)


## A height of the grid, NONE beyond its last row.
func _corner(g: Grid, i: int, j: int) -> int:
	return g.high[i + j * g.many.x] if i < g.many.x and j < g.many.y else NONE
