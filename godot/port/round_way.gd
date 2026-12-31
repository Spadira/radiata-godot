class_name PortRoundWay
extends RefCounted
## The way round the room that Cepheid circles on: a closed curve through the places 160 to 179 of the room (RoundWay_Methods). His script prepares it with
## the special question 16 and walks it with instruction 2003 (walk_way).

const FIRST := 160                 # places of the room it goes through
const LAST := 179
const AHEAD := 200.0               # cm along the way that he aims in front of himself

var runs := false                  # he is walking it
var goal := -1                     # number of the point he wants to
var at := 0                        # the point he passed last
var _me: PortFighter               # who walks it
var _track: PortTrack              # the curve; its time is the way along the ground, cm
var _whom: PortFighter             # goes to the point nearest to him, null = to any
var _back := false                 # against the order of the points
var _speed := 0.0                  # as for walk_to
var _bits := 0                     # the same


## RoundWay_Prepare: the curve through all the places there are, and back to the first. Fewer than two places = nobody can walk it.
func _init(who: PortFighter, ground: PortGround) -> void:
	_me = who
	var places: Array[Vector3] = []
	for n in range(FIRST, LAST + 1):
		var spot := ground.entry(n)
		if spot:
			places.append(spot[0])
	if places.size() < 2:
		return
	places.append(places[0])
	_track = PortTrack.new()
	_track.form = "curve"
	_track.before = 2
	_track.after = 2
	var far := 0.0
	for i in places.size():
		if i:
			far += _flat(places[i], places[i - 1])
		var slope := _slope(places, i)
		var p := places[i]
		_track.times.append(far)
		_track.keys.append(PackedFloat32Array([p.x, p.y, p.z, slope.x, slope.y, slope.z, slope.x, slope.y, slope.z]))


## Distance along the ground, cm.
static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Keys_SmoothVectors: how the curve goes through point i, both ways weighted with the length of the other one. Behind the ends it goes on as a parabola.
static func _slope(p: Array[Vector3], i: int) -> Vector3:
	var n := p.size()
	if n < 3:
		return Vector3.ZERO
	var before := p[i - 1] if i else 3 * (p[0] - p[1]) + p[2]
	var behind := p[i + 1] if i < n - 1 else 3 * (p[n - 1] - p[n - 2]) + p[n - 3]
	var comes := p[i] - before
	var goes := behind - p[i]
	var a := comes.length()
	var b := goes.length()
	return (comes * b + goes * a) / (a + b) if a and b else Vector3.ZERO


## Number of points; the last key is the first point again.
func size() -> int:
	return _track.times.size() - 1 if _track else 0


## Length of the whole way, cm.
func length() -> float:
	return _track.times[-1]


## Place of a point.
func point(i: int) -> Vector3:
	return _track.place(_track.times[i])


## Place after t cm along the way.
func place(t: float) -> Vector3:
	return _track.place(t)


## RoundWay_NearestPoint, with the height; of two equally near the first.
func nearest(place: Vector3) -> int:
	var best := INF
	var which := -1
	for i in size():
		var d := point(i).distance_to(place)
		if d < best:
			best = d
			which = i
	return which


## RoundWay_Begin: from the nearest point to the one nearest to his target; without a target `by` points on from the last goal (2 to 4, below 0 = back).
func begin(speed: float, bits: int, by: int) -> void:
	if not size():
		return
	_speed = speed
	_bits = bits
	_whom = _me.target
	at = nearest(_me.at)
	if _whom:
		goal = nearest(_whom.at)
	else:
		goal += by
		if by > 0 and goal >= size():
			goal -= size()
		elif by < 0 and goal < 0:
			goal += size()
	if at != goal:
		_pick()
		runs = true


## RoundWay_PickDirection: the shorter way round.
func _pick() -> void:
	var a := _track.times[at]
	var b := _track.times[goal]
	var on := b - a if at < goal else b + length() - a
	_back = length() - on < on


## RoundWay_Update, once in each round of his script: he walks to what lies 200 in front of him on the curve, until he has passed the point he wants to.
func step() -> void:
	if not runs:
		return
	if _whom and not _whom.shown:                        # RoundWay_FighterGone
		stop()
		return
	if at == goal:
		stop()
		return
	var next := posmod(at - 1 if _back else at + 1, size())
	var t := _track.times[at]
	var from := _flat(point(at), _me.at)
	var to := _flat(point(next), _me.at)
	var wide := absf(t - _track.times[next])
	wide = minf(wide, absf(wide - length()))
	var on := AHEAD + (wide * from / (from + to) if from + to > 0 else 0.0)
	t += -on if _back else on
	_me.walk_to(null, _speed, 0.0, _track.place(t), _bits)
	var reached := _track.times[next]
	if _back:
		reached -= length() if at < next else 0.0
	else:
		reached += length() if next < at else 0.0
	if t <= reached if _back else t >= reached:
		at = next
		if _whom:
			goal = nearest(_whom.at)
		_pick()


## Way_Stop: the walk along it is over, and he stands.
func stop() -> void:
	if runs:
		_whom = null
		_me.halt()
	runs = false
