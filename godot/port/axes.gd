class_name PortAxes
extends PortTrack
## A place, a turn or a size that a movement sets one axis at a time: kinds 10 to 15 of a track (Motion_SetValues), mostly in things of
## spells, rings, sparks and the titles of volty attacks. Out of data/moves_axes (tools/export_axes.py). To PortMoves it is a track like any other.

var _of: Array[PortTrack] = [null, null, null]      # x, y, z; null = that axis stays as it was
var _rest := Vector3.ZERO  # what an axis without a track has: 0, for a size 1


## Puts the tracks of a set where the movements in `all` (number -> PortMoves.Move) look for them. numbers: name of a node -> its number.
static func add_to(all: Dictionary, data: String, name: String, numbers: Dictionary) -> void:
	var path := data.path_join("moves_axes/%s.json" % name)
	if not FileAccess.file_exists(path):
		return
	var from: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for k: String in from:
		var m: PortMoves.Move = all.get(int(k))
		if not m:
			continue
		for node: String in from[k]:
			var i: int = numbers.get(node, -1)
			if i < 0:
				continue
			for t: Array in from[k][node]:
				var into: Dictionary = {"place": m.places, "turn": m.turns, "size": m.sizes}[t[0]]
				if not into.has(i):
					var fresh := PortAxes.new()
					fresh._rest = Vector3.ONE if t[0] == "size" else Vector3.ZERO
					into[i] = fresh
				(into[i] as PortAxes)._of[int(t[1])] = PortTrack.open(t.slice(2))
	for m: PortMoves.Move in all.values():               # a turn is only made when the third angle comes: without one the part keeps its own
		for i: int in m.turns.keys():
			if m.turns[i] is PortAxes and not m.turns[i]._of[2]:
				m.turns.erase(i)


## The three numbers at time x (rounds): centimetres, radians or times as large.
func _three(x: float) -> Vector3:
	var out := _rest
	for a in 3:
		if _of[a]:
			out[a] = _of[a].number(x)
	return out


## It counts as moving unless every axis has one key only.
func still() -> bool:
	return _of.all(func(t: PortTrack) -> bool: return t == null or t.still())


## Place or size at time x.
func place(x: float) -> Vector3:
	return _three(x)


## The turn at time x. All three go the other way round, in the order y, z, x (Quat_FromAnglesBack).
func turn(x: float) -> Quaternion:
	return _turn_of(_three(x))


## Out of three angles, radians.
static func _turn_of(a: Vector3) -> Quaternion:
	return Quaternion(Vector3.DOWN, a.y) * Quaternion(Vector3.FORWARD, a.z) * Quaternion(Vector3.LEFT, a.x)


## Gliding in, u from 0 to 1: every axis from what it has to its first key; only the slope of that key bends the way.
func _three_in(from: Vector3, u: float) -> Vector3:
	var out := from
	for a in 3:
		if _of[a]:
			out[a] = _of[a].number_in(from[a], u)
	return out


## The same for places. A size begins at 0 as the turns below do, by the same slip.
func place_in(from: Vector3, u: float) -> Vector3:
	return _three_in(from if _rest == Vector3.ZERO else Vector3.ZERO, u)


## And for turns. A slip of the original: the angles begin at the roll of the part, which is 0, and not at the present ones (Motion_GlideFromHere).
func turn_in(_from: Quaternion, u: float) -> Quaternion:
	return _turn_of(_three_in(Vector3.ZERO, u))
