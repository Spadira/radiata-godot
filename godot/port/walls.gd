class_name PortWalls
extends RefCounted
## Walls that vanish when the camera comes near them (Room_FadeInFront, 002712b0). A ball lies round a point beside the camera; every marked part of the
## room that it touches goes, the others come back. A fade that has begun is finished before the part is asked again.
## In the game's own numbers: centimetres, heights grow downwards.

var _place := Vector3.ZERO  # of the ball, seen from the camera
var _radius := 0.0  # of the ball
var _time := 0.0                   # rounds a fade takes; 0 = at once
var _parts: Array = []             # [nodes, shapes, opacity now, where it goes, what it was a round ago]

static var _in_fights := {}  # room -> its walls in a fight


## info: the room in rooms.json. Rooms without "fade" have no such walls.
static func open(info: Dictionary) -> PortWalls:
	var w := PortWalls.new()
	var f: Variant = info.get("fade")
	if f:
		w._place = Vector3(f["place"][0], f["place"][1], f["place"][2])
		w._radius = f["radius"]
		w._time = f["time"]
		for p: Array in f["parts"]:
			w._parts.append([p[0], p[1].map(_shape), 1.0, 1.0, 1.0])
	return w


## The walls of a room in a fight: its start script gives another order while flag dc is on (battle/walls.json, tools/export_fight_walls.py). Mostly it gives one only then.
static func of_fight(data: String, room: String) -> PortWalls:
	if _in_fights.is_empty():
		var file := data.path_join("battle/walls.json")
		if FileAccess.file_exists(file):
			_in_fights = PortKnown.take(file)
		else:
			push_warning("no walls for fights: run SETUP.cmd again")
	return open({"fade": _in_fights.get(room)})


## [box?, centre, half size, matrix of its node]
static func _shape(s: Array) -> Array:
	var m := Transform3D(Vector3(s[7], s[11], s[15]), Vector3(s[8], s[12], s[16]), Vector3(s[9], s[13], s[17]), Vector3(s[10], s[14], s[18]))
	return [int(s[0]) == 0, Vector3(s[1], s[2], s[3]), Vector3(s[4], s[5], s[6]), m]


## Where the middle of the ball is: beside the camera, in the axes of the camera, so it tips over with it (Follow_WorkOut, bit 6). eye and target in cm, heights grow
## downwards; roll in radians. All rooms that use it only have a height; which way x and z would count was not looked up.
func ball(eye: Vector3, target: Vector3, roll := 0.0) -> Vector3:
	var ahead := (target - eye).normalized()
	if ahead == Vector3.ZERO:
		return eye + _place
	var down := (Vector3.UP - ahead * ahead.y).normalized()                          # +y is down in the game's numbers
	if absf(ahead.y) > 0.9999:                                                       # straight down or up: the lower edge of the picture shows towards -z or +z
		down = ahead.cross(ahead.cross(Vector3(0, 0, ahead.y))).normalized()
	down = down.rotated(ahead, roll)
	return eye + down.cross(ahead) * _place.x + down * _place.y + ahead * _place.z


## One round. eye, target, roll: the camera in use, also that of a scene. at_once: just come in, nothing is seen fading.
func step(eye: Vector3, target: Vector3, roll := 0.0, at_once := false) -> void:
	var middle := ball(eye, target, roll)
	for p: Array in _parts:
		p[4] = p[2]
		if p[2] == p[3] or at_once:
			p[3] = 0.0 if p[1].any(_touched.bind(middle)) else 1.0
		p[2] = p[3] if at_once or _time <= 0 else move_toward(p[2], p[3], 1.0 / _time)
		if at_once:
			p[4] = p[2]


## Does the ball touch this shape (a box or a ball that turns with its node)?
func _touched(s: Array, ball: Vector3) -> bool:
	var m: Transform3D = s[3]
	var size := m.basis.get_scale().abs()
	if not s[0]:
		return ball.distance_to(m * s[1]) <= _radius + s[2].x * maxf(size.x, maxf(size.y, size.z))
	var off: Vector3 = ((m.affine_inverse() * ball - s[1]).abs() - s[2]) * size
	return off.max(Vector3.ZERO).length() <= _radius


## Is a wall fading just now?
func fades() -> bool:
	return _parts.any(func(p: Array) -> bool: return p[2] != p[4])


## Opacity of every node that can vanish, 0 to 1; u = how much of the round is over.
func opacity(u := 1.0) -> Dictionary:
	var out := {}
	for p: Array in _parts:
		for n: float in p[0]:
			out[int(n)] = minf(lerpf(p[4], p[2], u), out.get(int(n), 1.0))
	return out
