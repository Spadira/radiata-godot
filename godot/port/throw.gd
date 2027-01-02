class_name PortThrow
extends RefCounted
## Being pushed or thrown: sliding on the ground, flying, landing, bouncing once. y grows downwards, one step is 1/60 s.
## Throw_Set, Throw_Begin, Throw_Step, Throw_Slow, Throw_Update, Throw_CountPictures of the game.

const FALL := 2 * 980.665 / 3600   # what each step adds to the speed downwards
const DRAG := 0.19 / 3600  # what the air takes, times the square of the speed
const GRIP := 0.74                 # of the speed is left on the ground after each step
const CLASSES := [[0.0, 0.0], [1.5, 0.92], [1.3, 0.94], [1.2, 0.96], [1.1, 0.98], [1.0, 1.0], [0.9, 1.02], [0.8, 1.04], [0.7, 1.06], [0.5, 1.08], [0.2, 1.1]]      # table 3f3410: weight, drag

enum {GROUND, RISES = 2, FALLS, BOUNCES, FALLS_AGAIN}

var weight := 1.0                  # 0 = cannot be thrown
var drag := 1.0  # of the class of weight, times DRAG
var state := GROUND  # part of the flight
var speed := Vector3.ZERO  # units in a round
var parts := [-1.0, -1.0, -1.0, -1.0]      # how long the movement takes for rising, falling, bouncing, falling again; -1 = not known
var _next := Vector3.INF           # is set, has not begun
var bounces := false                # once, when he lands
var _was_down := false  # is never asked
var _touched := false         # he has landed in this round and goes up again


## Weight and drag of a class (0 to 10); 0 or an unknown one cannot be thrown.
func of_class(n: int) -> void:
	weight = CLASSES[n][0] if n >= 0 and n < CLASSES.size() else 0.0
	drag = CLASSES[n][1] if n >= 0 and n < CLASSES.size() else 0.0


## up: radians above the ground; way: the direction, 0 = along z.
func prepare(push: float, up: float, way: float) -> void:
	if weight:
		_next = Vector3(sin(way) * cos(up), -sin(up), cos(way) * cos(up)) * (push / weight)


## A throw by its way, laid ready for begin(): units in a round, y down, x and z as he sees them when `looks` (radians) is where he looks. The weight does not count, but whoever has
## none is not thrown. Throw_SetWay of the game.
func lay(by: Vector3, looks: float) -> void:
	if weight:
		_next = by.rotated(Vector3.UP, looks)


## Nothing is left of it, neither of the one that runs nor of the one that is laid ready.
func stop() -> void:
	state = GROUND
	speed = Vector3.ZERO
	_next = Vector3.INF
	_touched = false


## Is he in the air?
func flies() -> bool:
	return state != GROUND


## Is he still on his first way, up or down? No longer so from the round he first touches the ground, even if he bounces up again.
func has_not_landed() -> bool:
	return state in [RISES, FALLS]


## Is he thrown, or is a throw laid ready?
func is_set() -> bool:
	return flies() or _next.is_finite()


## Has he come down in this round and goes up again?
func springs() -> bool:
	return _touched


## Is anything left of the push?
func moves() -> bool:
	return state != GROUND or speed != Vector3.ZERO


## times: the moments of the movement at which it leaves the highest point, lands, is highest again and lands again; now: where the movement is.
func begin(times: Array = [], now := 0.0) -> void:
	if not _next.is_finite():
		return
	speed = _next
	_next = Vector3.INF
	bounces = true
	_was_down = false
	_touched = false
	if speed.y == 0:
		return
	parts = [-1.0, -1.0, -1.0, -1.0]
	var from := now
	for i in mini(times.size(), 4):
		if from < times[i]:
			parts[i] = times[i] - from
		else:
			bounces = false
		from = times[i]
	if times.is_empty():
		bounces = true
	state = RISES if speed.y <= 0 else FALLS


## One that does not fall: the way up is taken off, or in the air the whole push. drop: it does not come at all.
func brake(drop: bool, in_air: bool) -> void:
	if drop or not _next.is_finite():
		_next = Vector3.INF
		return
	if in_air:                                           # Fighter_BrakeFlight: sideways he goes on with half of the new push, the height stays
		speed.x = 0.5 * _next.x
		speed.z = 0.5 * _next.z
		_next = Vector3.INF
		return
	_next.y = 0
	begin()


## The way of this step. high: how far above the ground he is before it. True in `landed` = it changed what the movement has to do.
func step(high: float) -> Vector3:
	var down := state in [FALLS, FALLS_AGAIN] and high < 0.1
	var way := speed
	_slow(state == GROUND or _touched)                   # Throw_Step: the round in which he bounces up is braked like one on the ground, and has no gravity
	_touched = false
	if state in [RISES, BOUNCES] and speed.y >= 0:
		state += 1
	if down:                                             # the ground is noticed one step after it was reached
		speed.x *= 0.5
		speed.z *= 0.5
		if state == FALLS and bounces:
			speed.y *= -0.5
			state = BOUNCES
			_touched = true
		else:
			state = GROUND
			speed = Vector3.ZERO
	return way


## What friction, weight and air leave of the speed after this round (Throw_Slow).
func _slow(on_ground: bool) -> void:
	speed = _slower(speed, on_ground)


## The same for any speed: on the ground friction, in the air the fall, on both the air. Below 0.05 he stands.
func _slower(v: Vector3, on_ground: bool) -> Vector3:
	if on_ground:
		v.x *= GRIP
		v.z *= GRIP
	else:
		v.y += FALL
	v *= maxf(1 - DRAG * drag * v.length_squared(), 0)
	if v.length() < 0.05:
		v.x = 0
		v.z = 0
	return v


## How fast the movement must run so that this part of it ends with this part of the flight.
func hurry(high: float) -> float:
	if state == GROUND or parts[state - RISES] < 0:
		return 1.0
	var v := speed
	var y := -high
	var n := 0
	while (v.y < 0 if state in [RISES, BOUNCES] else y < 0) and n < 1000:
		y += v.y
		v = _slower(v, false)  # Throw_CountPictures (002b2660) predicts in air even on the first bounce step.
		n += 1
	return parts[state - RISES] / maxi(n, 1)
