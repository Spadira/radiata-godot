class_name PortFacing
extends RefCounted
## Parts of a room that heed the camera (Models_CullAll, Object_FaceCamera; tools/export_facing.py): walls, doors and beams that are only there while one looks at their front, some of which fade
## when seen edge-on, pictures that turn to the camera, as the moon, and things that have one version for near and another for far (DetailGroup_Update).

const FRONT := 1                   # mark of an entry on the disc: only seen from its front
const FADES := 0x800               # with FRONT: fades when seen edge-on
const EDGE := 0.25                 # how squarely the front has to face the eye for all of it to be seen
const TURNS := 0x70                # turns to the camera: 10 round x, 20 y, 40 z
const GLOWS := 0x1000              # drawn with the soft glow (glow.gd)

static var _all := {}              # facing.json, read once
static var _near_far := {}         # near_far.json, read once

var shares := {}                   # node -> how much of it is seen, 0 to 1
var glowing: Array[int] = []       # nodes marked for the soft glow (glow.gd)
var _rows: Array = []              # [node, what, node whose front counts, its place at first, its own second place]
var _versions: Array = []          # [place in the game's cm, how deep in the picture the near version is seen at most, its nodes, those of the far one]
var _motion: PortMotion            # where the parts are now


## The list of a room, id = its number in hex. Parts seen from their front only are taken out of the hidden ones of `room`; null in a place (12 numbers) = not to be used.
static func open(data: String, id: String, motion: PortMotion, room: Room) -> PortFacing:
	_read(data)
	var f := PortFacing.new()
	f._motion = motion
	for r: Array in _all.get("rooms", {}).get(id, []):
		var m: Array = r[3]
		if int(r[1]) & GLOWS:
			f.glowing.append(int(r[0]))
		if int(r[1]) & (FRONT | TURNS) and not m.any(func(x: Variant) -> bool: return x == null):
			f._rows.append([int(r[0]), int(r[1]), int(r[2]), _placed(m), _placed(r[4]) if r.size() > 4 else Transform3D.IDENTITY])
			if int(r[1]) & FRONT:                                # the converter takes them for hidden
				room.unhide(int(r[0]))
	for r: Array in _near_far.get(id, []):
		f._versions.append([Vector3(r[0], r[1], r[2]), float(r[3]), r[4], r[5]])
	return f


## Twelve numbers, three rows, as a place in the game's cm.
static func _placed(m: Array) -> Transform3D:
	return Transform3D(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]), Vector3(m[3], m[7], m[11]))


## facing.json and near_far.json, once.
static func _read(data: String) -> void:
	if not _all and FileAccess.file_exists(data.path_join("facing.json")):
		_all = PortKnown.take(data.path_join("facing.json"))
	if not _near_far and FileAccess.file_exists(data.path_join("near_far.json")):
		_near_far = PortKnown.take(data.path_join("near_far.json"))


## The parts of figure `file` that are marked for the soft glow.
static func glowing_of(data: String, file: String) -> Array[int]:
	_read(data)
	var out: Array[int] = []
	for r: Array in _all.get("figures", {}).get(file, []):
		if int(r[1]) & GLOWS:
			out.append(int(r[0]))
	return out


## Once a picture, with the camera's place `eye`: works out how much of each one-sided part is seen (Models_CullAll 001f3da0) and turns pictures to the camera.
## The front is that of Object_Matrix 001b3e40, which holds the part's own second place and turn as well.
## Returns the nodes whose share (shares, 0 to 1) is another one now; the caller paints them.
func look(eye: Transform3D, room: Room) -> Array[int]:
	var out: Array[int] = []
	var from := Vector3(eye.origin.x, -eye.origin.y, -eye.origin.z) * 100
	var angles := eye.basis.get_euler()
	for r: Array in _rows:
		var p: PortMotion.Part = _motion.parts.get(r[2])
		var at: Transform3D = p.seen if p and p.seen != Transform3D.IDENTITY else p.world if p else r[3]
		if r[1] & FRONT:
			if p:                                                # a part that moves: only its first place is known there
				at *= r[4]
			var square := -at.basis.z.normalized().dot((at.origin - from).normalized())
			var share := 0.0 if square < 0 else minf(square / EDGE, 1) if r[1] & FADES else 1.0
			if shares.get(r[0], 1.0) != share:
				shares[r[0]] = share
				out.append(r[0])
		if r[1] & TURNS:
			var own := _to_godot(at.basis).get_euler()
			var way := towards(own, angles, int(r[1]) >> 4)
			room.put_turned(r[0], Transform3D(Basis.from_euler(way).scaled_local(at.basis.get_scale().abs()), Vector3(at.origin.x, -at.origin.y, -at.origin.z) * 0.01))
	for v: Array in _versions:
		var near := is_near(eye, v[0], v[1])
		for i in 2:
			var share := 1.0 if near == (i == 0) else 0.0
			for n: float in v[2 + i]:
				if shares.get(int(n), 1.0) != share:
					shares[int(n)] = share
					out.append(int(n))
	return out


## Whether a thing at `place` (the game's cm) shows its version for near: when it is at most `most` cm deep in the picture, or behind the camera (DetailGroup_Update 001e6a30). Its distance to the side does not count.
static func is_near(eye: Transform3D, place: Vector3, most: float) -> bool:
	return -eye.basis.z.normalized().dot(Vector3(place.x, -place.y, -place.z) * 0.01 - eye.origin) * 100 <= most


## Angles (radians, Godot's order y x z) of something that turns to the camera: own = its own, angles = those of the camera, which: 1 round x, 2 y, 4 z.
## Object_FaceCamera 001ce5a0: x and z of the camera with the other sign and half a turn on y in every case, so that it looks towards the camera and not the same way.
static func towards(own: Vector3, angles: Vector3, which: int) -> Vector3:
	return Vector3(-angles.x if which & 1 else own.x, (angles.y if which & 2 else own.y) + PI, -angles.z if which & 4 else own.z)


## The same turn as Godot counts: y and z of the game point the other way.
static func _to_godot(b: Basis) -> Basis:
	return Basis(Vector3(b.x.x, -b.x.y, -b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z))
