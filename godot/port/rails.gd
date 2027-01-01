class_name PortRails
extends RefCounted
## The walking camera: every room has finished flights, and where he stands chooses the moment (camera.md of radiata-decomp).

const USUAL := 33.3985              # degrees: nine of ten cameras on the disc

## One flight of the camera: where it stands and what it looks at, by the same moment.
class Rail:
	var number := 0  # area of the floor it belongs to
	var eye: Variant               # PortTrack or Vector3
	var target: Variant  # PortTrack or Vector3, what it looks at
	var view: PortTrack  # of the angle in radians, if the room's motion changes it; null = it stays at the next
	var angle := USUAL  # degrees across, in a 4:3 picture: what its camera has from the file

	## A place on the way t of the rail; what does not move is a single point.
	static func at(x: Variant, t: float) -> Vector3:
		return x.place(t) if x is PortTrack else x

	## [how far, when]: the nearest key first, then ten points between its neighbours, again and again
	func nearest(p: Vector3) -> Vector2:
		if not target is PortTrack or target.keys.size() < 2:
			return Vector2(at(target, 0).distance_to(p), 0)
		var k: PackedFloat32Array = target.times
		var last := k.size() - 1
		var best := INF
		var j := 0
		for i in k.size():
			var d: float = target.place(k[i]).distance_to(p)
			if d < best:
				best = d
				j = i
		var ring: bool = target.place(k[0]).distance_to(target.place(k[last])) < 0.017
		if ring and j == last:
			j = 0
		var end := k[last]
		var lo := k[last - 1] if j == 0 and ring else k[maxi(j - 1, 0)]
		var hi := k[mini(j + 1, last)]
		while true:
			var wide := hi - lo if lo < hi else hi + end - lo
			var q := PackedFloat32Array()
			best = INF
			j = 0
			for i in 10:
				var t := lo + wide * i / 9
				if t >= end and i < 9 and i > 0:
					t -= end
				q.append(hi if i == 9 else t)
				var d: float = target.place(q[i]).distance_to(p)
				if d < best:
					best = d
					j = i
			var far: float = target.place(q[maxi(j - 1, 0)]).distance_to(target.place(q[mini(j + 1, 9)]))
			if wide < 0.08 and (far < 0.4 or wide < 0.0001):   # a jump in the line would never end
				return Vector2(best, q[j])
			lo = q[maxi(j - 1, 0)]
			hi = q[mini(j + 1, 9)]
		return Vector2.ZERO

var rails: Array[Rail] = []  # of this room
var eye := Vector3.ZERO  # where the camera is, as the game counts
var target := Vector3.ZERO  # what it looks at
var view := USUAL                  # degrees across, in a 4:3 picture
var angles := {}                   # name of a camera of this room -> degrees, those that do not have the usual ones
var _now: Rail  # rail it is on
var _asked: Rail                   # the one changed() has seen
var _wish := 0  # rail the floor has asked for last, 0 = none
var _left := 0.0                   # of a change from one rail to another
var begins := true                 # the walking camera has just begun, or a scene still has it: the floor may say how long changes take
var _often := 60.0                 # rounds a change takes, until it begins again
var _long := 1.0  # rounds that change takes
var _from: Array = []  # eye, target and view when it began
var _view_to := NAN  # view of the rail it goes to, as it was when the change began; NAN = not looked up yet


## The rails of a room as the exporter wrote them (rails in walk.json). own_angles: name of a camera -> degrees (tools/export_angles.py).
static func open(info: Dictionary, own_angles := {}) -> PortRails:
	var r := PortRails.new()
	r.angles = own_angles
	for one: Dictionary in info["rails"]:
		var x := Rail.new()
		x.number = int(one["number"])
		x.eye = _value(one["eye"])
		x.target = _value(one["target"])
		x.view = PortTrack.open(one["view"]) if one["view"] else null
		x.angle = r.angle_of("RailCam%02d" % x.number)
		r.rails.append(x)
	return r


## Begins without a rail: the first one is taken at once (Rails_Start).
func begin() -> void:
	_now = null
	_wish = 0
	_left = 0
	begins = true


## Has another rail been taken since this was asked last?
func changed() -> bool:
	var other := _now != _asked
	_asked = _now
	return other


## How wide a camera of this room sees, degrees across a 4:3 picture.
func angle_of(called: String) -> float:
	return angles.get(called, USUAL)


## The next round comes over from there within so many rounds: a scene gives the camera back.
func come_from(eye_: Vector3, target_: Vector3, view_: float, rounds: float) -> void:
	_from = [eye_, target_, view_]
	_view_to = NAN
	_long = rounds
	_left = rounds


## Is it on its way from one rail, or from a scene, to where it belongs?
func changes() -> bool:
	return _left > 0


## A track of the exporter, or a place that never changes.
static func _value(v: Array) -> Variant:
	return PortTrack.open(v) if v[0] is String else Vector3(v[0], v[1], v[2])


var _owed := []                    # place and floor of the last round that was left out while a scene is skipped


## The round that was left out, so that the next one glides from there and not from an old rail.
func catch_up() -> void:
	if not _owed:
		return
	var last := _owed
	var starts := begins
	_owed = []
	begins = true
	_follow(last[0], last[1], 1.0)
	begins = starts


## area: the number of the camera area he stands in, 0 = none.
func follow(p: Vector3, area: int, count := 1.0) -> void:
	if not rails:
		return
	if PortSkip.now and begins:                          # a camera of a scene is on, so each round starts anew: nobody sees it, only the last one counts
		_owed = [p, area]
		begins = false
		return
	catch_up()
	_follow(p, area, count)


## The round itself.
func _follow(p: Vector3, area: int, count: float) -> void:
	if begins:
		_often = 60.0                                      # every start says -1, which is 60, and forgets what the floor asked for (Camera_StartRails 00279d10, Rails_Start 002c01e0)
		_wish = 0
		_left = 0                                          # and a change that still ran
	if area & 255:
		if rails.any(func(r: Rail) -> bool: return r.number == area & 255):      # one the room does not have changes nothing (Rails_Demand 002bf190)
			_wish = area & 255
		if begins:                                         # only now, not at each change (Rails_AskFloor 002bfda0)
			var many := area >> 16 & 255
			_often = 60.0 if many == 0 else 0.0 if many == 255 else float(many)
	var at_once := begins                              # a start has no rail before it
	begins = false
	var best := Vector2(INF, 0)
	var rail: Rail
	for r in rails:
		if _wish and r.number != _wish:
			continue
		var n := r.nearest(p)
		if n.x < best.x:
			best = n
			rail = r
	if _now and rail != _now and not at_once:
		_long = _often
		_left = _long
		_from = [eye, target, view]
		_view_to = NAN
	_now = rail
	eye = Rail.at(rail.eye, best.y)
	target = Rail.at(rail.target, best.y)
	view = rad_to_deg(rail.view.number(best.y)) if rail.view else rail.angle
	if _left > 0:                                      # the first round still shows the old place; the view goes to what it was on the new rail when the change began, and is eased twice (Rails_Blend 002bf2d0, Rails_BeginBlend 002bf530)
		if is_nan(_view_to):
			_view_to = view
		var u := smoothstep(0, 1, 1 - _left / _long)
		eye = _from[0].lerp(eye, u)
		target = _from[1].lerp(target, u)
		view = lerpf(_from[2], _view_to, smoothstep(0, 1, u))
		_left = maxf(_left - count, 0)
