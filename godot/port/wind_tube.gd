class_name PortWindTube
extends RefCounted
## Wind in a tube: a thing of a scene or of the film of a volty attack carries it, and all hair inside is blown along its axis (WindTube_Force 001ba230). Strong in the middle, weaker with the
## distance from there; the tube has no ends. Its movement says how strong it is. data/hair/tubes.json (tools/export_wind_tubes.py). It blows as long as somebody holds it.

const FLIP := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))      # from the axes of Godot to those of the game and back

static var _all: Variant = null    # tubes.json, read once
static var _alive: Array[WeakRef] = []      # all there are

var values := [0.0, 0.0, 0.0]      # strength, random part, radius: what a movement can change
var reach := 0.0                   # at this distance half of the strength is left
var _home := Transform3D.IDENTITY  # where it is in the figure (cm, heights grow downwards)
var _back := Transform3D.IDENTITY  # from the room into the tube
var _way := Vector3.UP             # where it blows to
var _moves := {}                   # movement -> [[which value, PortTrack], ..]


## The wind of a figure, by the number of its file; null = it has none.
static func open(data: String, file: String) -> PortWindTube:
	if _all == null:
		_all = PortKnown.json(data.path_join("hair/tubes.json"))
	if not _all.has(file):
		return null
	var from: Dictionary = _all[file]
	var t := PortWindTube.new()
	var w: Array = from["wind"]
	t.values = [float(w[0]), float(w[1]), float(w[2])]
	t.reach = w[3]
	var m: Array = from["place"]
	t._home = Transform3D(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]), Vector3(m[3], m[7], m[11]))
	for movement: String in from["moves"]:
		t._moves[int(movement)] = from["moves"][movement].map(func(x: Array) -> Array: return [int(x[0]), PortTrack.open(x[1])])
	_alive.append(weakref(t))
	return t


## Those that blow now.
static func all() -> Array[PortWindTube]:
	var out: Array[PortWindTube] = []
	for w: WeakRef in _alive:
		var t: PortWindTube = w.get_ref()
		if t:
			out.append(t)
	if out.size() < _alive.size():
		_alive.assign(out.map(func(t: PortWindTube) -> WeakRef: return weakref(t)))
	return out


## One round: the movement of the figure and its time (1/60 s), and where the figure is in the room.
func step(movement: int, time: float, root: Transform3D) -> void:
	for t: Array in _moves.get(movement, []):
		values[t[0]] = t[1].number(time)
	var here := Transform3D(FLIP * root.basis * FLIP, Vector3(root.origin.x, -root.origin.y, -root.origin.z) * 100) * _home
	_way = here.basis * Vector3(0, -1, 0)
	_back = here.affine_inverse()


## What it does to a point of hair (cm in the room): cm in a second. chance: 0 to 1.
func force(place: Vector3, chance: float) -> Vector3:
	var p := _back * place
	if p.x * p.x + p.z * p.z > values[2] * values[2]:
		return Vector3.ZERO
	return _way * ((values[0] + values[1] * chance) * reach * reach / (reach * reach + p.length_squared()))
