class_name PortArc
extends RefCounted
## A throw that a script gives somebody (command 2a): kind 3 at an angle, coming to rest on the ground after some bounces; kind 6 ends at a place, as the falls into the holes of room 18a.
## Arc_SetAngle, Arc_SetTarget, Arc_Step, Arc_Bounce and Mover_Update of the game. Centimetres and SECONDS; y grows downwards.

const ROUND := 1 / 60.0            # seconds
const TOO_SLOW := 50.0             # cm in a second: with less upwards he does not bounce again

var over := false                  # he is there, or lies still
var bounces := false               # kind 3: the ground ends it, not the time
# Arc_Step compares two single-precision fields exactly, including after
# repeated additions. Rounding only on the final comparison changes arrivals.
var _seconds := PackedFloat32Array([0.0, INF, ROUND])
var _time: float:
	get: return _seconds[0]
	set(value): _seconds[0] = value
var _long: float:
	get: return _seconds[1]
	set(value): _seconds[1] = value                   # so many seconds until he is there
var _way := 0.0                    # direction along the ground, radians, 0 = towards larger z
var _along := 0.0                  # speed along the ground
var _up := 0.0                     # speed upwards at the beginning
var _weight := 0.0                 # gravity, cm in a second, each second
var _keeps := 0.0                  # share of the speed that is left after a bounce
var _was := Vector3.ZERO           # way made until the round before


## At an angle (above the ground, at most a quarter turn), towards `way`; only the size of the speed counts (Arc_SetAngle).
static func at_angle(way: float, speed: float, angle: float, weight: float, keeps: float) -> PortArc:
	var a := PortArc.new()
	a.bounces = true
	a._way = way
	angle = clampf(angle, -PI / 2, PI / 2)
	a._up = sin(angle) * absf(speed)
	a._along = cos(angle) * absf(speed)
	a._weight = weight
	a._keeps = keeps
	return a


## Ends exactly `to` further on. The speed given is the one upwards, or with `ground` the one along the ground; the other one follows from it (Arc_SetTarget).
static func to_place(to: Vector3, ground: bool, speed: float, weight: float) -> PortArc:
	var a := PortArc.new()
	var far := Vector2(to.x, to.z).length()
	if far == 0:                                         # straight up or down: the original divides by 0 here
		a.over = true
		return a
	speed = absf(speed)
	a._way = atan2(to.x, to.z)
	a._weight = weight
	if ground:
		a._along = speed
		a._up = (-to.y * speed * speed + far * far * weight / 2) / (speed * far)
	else:
		a._up = speed
		a._along = weight * far / (2 * speed) if to.y == 0 else (-speed * far + sqrt(speed * speed * far * far + 2 * to.y * far * far * weight)) / (2 * to.y)
	a._long = far / a._along
	a.over = not (is_finite(a._long) and is_finite(a._up))  # out of reach with that speed: he stays; no script of the game asks for it
	return a


## One round of 1/60 s: how far he gets in it. The first one gives nothing yet, as in the game (Arc_Step).
func step() -> Vector3:
	if over:
		return Vector3.ZERO
	# Arc_Step clears the output before the exact-end test. Overshoot still lands at the target.
	if _time == _long:
		over = true
		return Vector3.ZERO
	_time = minf(_time, _long)
	var now := Vector3(sin(_way) * _along * _time, -(_up * _time - _weight * _time * _time / 2), cos(_way) * _along * _time)
	if _time >= _long:
		over = true
	else:
		_time += _seconds[2]
	var by := now - _was
	_was = now
	return by


## He has touched the ground: up again with a share of the speed, or it is over (Arc_Bounce).
func bounce() -> void:
	_up = absf(_up - _weight * _time) * _keeps
	_along *= _keeps
	_time = ROUND
	_was = Vector3.ZERO
	over = _up < TOO_SLOW
