class_name PortTrack
extends RefCounted
## One value that moves over time: a place, a turn, a number. Keys and curves as the game has them (motions.md of radiata-decomp).
## Numbers stay the game's: 100 = 1 m, heights grow downwards, 60 = one second.

var form := ""  # one of FORMS: how it goes from key to key
var before := 0  # what it does before the first key: 0 stands still, 1 and 2 begins anew, 3 back and forth
var after := 0  # and behind the last
var times := PackedFloat32Array()  # of the keys, rounds
var keys: Array[PackedFloat32Array] = []         # without the time


const FORMS := ["line", "curve", "short", "double", "uneven", "arc"]      # as tools/pack_moves.py writes them

## The same out of a packed file: where its numbers begin, how many keys, how many numbers each.
static func packed(which: int, rule_before: int, rule_after: int, floats: PackedFloat32Array, from: int, count: int, wide: int) -> PortTrack:
	var t := PortTrack.new()
	t.form = FORMS[which]
	t.before = rule_before
	t.after = rule_after
	t.times = floats.slice(from, from + count)
	for k in count:
		t.keys.append(floats.slice(from + count + k * wide, from + count + (k + 1) * wide))
	return t


## from: [form, before, after, keys]
static func open(from: Array) -> PortTrack:
	var t := PortTrack.new()
	t.form = from[0]
	t.before = int(from[1])
	t.after = int(from[2])
	for k: Array in from[3]:
		t.times.append(k[0])
		t.keys.append(PackedFloat32Array(k.slice(1)))
	return t


# What was looked up last. In most rounds the time still lies between the same two keys.
var _i := 0                        # the key before the time, the one behind it, how far between them
var _j := 0  # key behind it
var _u := 0.0  # 0 to 1
var _known_i := -1                 # the two keys the values below belong to
var _known_j := -1  # second one
var _a: Variant                    # Vector3, or Quaternion ready for _arc
var _b: Variant  # value there
var _out := Vector3.ZERO           # how a curve leaves the first and reaches the second
var _in := Vector3.ZERO  # slope there
var _near := false                 # nearly the same turn
var _single: Variant = null        # the value of a track with one key


var _more := 0                     # rounds of the whole curve to put on top (rule 5), below 0 before the first key
var _straight := false             # rule 4: the time lies outside and is taken as it is, _at
var _at := 0.0  # that time, rounds
var _ring := false                 # rule 2: the last stretch leads to the value of the first key


## Finds the two keys round time x and how far it is between them; outside the keys by the rules before and after
## (docs/motions.md of radiata-decomp; Fold and FindPair of each curve). In 1 to 3 and 5 the time is put back by whole lengths.
func _between(x: float) -> void:
	if x >= times[_i] and _j > _i and x < times[_j]:
		_more = 0
		_straight = false
		if _ring != (after == 2):
			_rings(after == 2)
		_u = (x - times[_i]) / (times[_j] - times[_i])
		return
	var last := times.size() - 1
	_u = 0.0
	_more = 0
	_straight = false
	if last == 0:
		_i = 0
		_j = 0
		return
	var span := times[last] - times[0]
	var early := x < times[0]
	_rings((before if early else after) == 2)
	if early or x >= times[last]:
		var rule := before if early else after
		if span <= 0.0 or rule == 0 or rule > 5:
			_i = 0 if early else last
			_j = _i
			return
		var rounds := int((x - times[0]) / span) - (1 if early else 0)      # the time of the last key itself counts as outside already
		if rule == 4:
			_straight = true
			_at = x
			_i = 0 if early else last - 1
			_found = _i  # FindPair also moves the search cursor when extrapolating.
			_j = _i + 1
			_u = (x - times[_i]) / maxf(times[_j] - times[_i], 0.0001)
			return
		if rule == 5:
			_more = rounds
		x -= rounds * span
		if rule == 3 and rounds & 1:
			x = times[0] + times[last] - x
	if _jumbled < 0:
		_jumbled = 0
		for k in last:
			if times[k + 1] < times[k]:
				_jumbled = 1
	_i = _from_last(x) if _jumbled else clampi(times.bsearch(x, false) - 1, 0, last - 1)
	_j = _i + 1
	var wide := times[_j] - times[_i]
	_u = (x - times[_i]) / wide if wide > 0.0 else 0.0


var _jumbled := -1                 # 1 = the times of the keys do not only grow, 0 = they do, -1 = not looked yet
var _found := 0                    # with such times: the key before the time looked up last

## The key before time x in a track whose times are jumbled, 85 of them all: which one is found depends on where the search begins, so it goes step by step from the
## pair found last, first back and then on (FindPair of each curve, as CurveTurnLine_FindPair).
func _from_last(x: float) -> int:
	var i := _found
	while i > 0 and x < times[i]:
		i -= 1
	while i + 1 < times.size() and not x < times[i + 1]:
		i += 1
	_found = i
	return mini(i, times.size() - 2)


## A movement begins anew: the next search begins at the first key (method 15 of a curve, "Forget").
func forget() -> void:
	_found = 0
	if _jumbled != 0:
		_i = 0
		_j = 0


## Notes whether rule 2 holds; what was kept of the last pair of keys is void when that changes.
func _rings(on: bool) -> void:
	if on != _ring:
		_ring = on
		_known_i = -1


## The key a stretch leads to: with rule 2 the last one has the value (and the slope in) of the first.
func _goal() -> PackedFloat32Array:
	return keys[0] if _ring and _j == times.size() - 1 else keys[_j]


## Value of a track of single numbers.
func number(x: float) -> float:
	if times.is_empty():
		return 0.0
	_between(x)
	var p := keys[_i]
	var q := _goal()
	var u := _u
	var more := (keys[-1][0] - keys[0][0]) * _more if _more else 0.0      # rule 5: a whole rise for every round
	if form == "curve":
		if _straight:                                    # with the slope of the first key, behind the last one too: a slip of the original
			return keys[0][0] + keys[0][2] / (times[1] - times[0]) * (_at - times[0])
		return lerpf(p[0], q[0], u * u * (3 - 2 * u)) + (1 - u) * (1 - u) * u * p[2] + (u - 1) * u * u * q[1] + more
	return lerpf(p[0], q[0], u) + more


## One key, so always the same value.
func still() -> bool:
	return times.size() == 1


## Value of a track of three numbers.
func place(x: float) -> Vector3:
	if times.is_empty():
		return Vector3.ZERO
	if _single != null and times.size() == 1:
		return _single
	_between(x)
	if _i != _known_i or _j != _known_j:
		_known_i = _i
		_known_j = _j
		var p := keys[_i]
		var q := _goal()
		_a = Vector3(p[0], p[1], p[2])
		_b = Vector3(q[0], q[1], q[2])
		if form == "curve":
			_out = Vector3(p[6], p[7], p[8])
			_in = Vector3(q[3], q[4], q[5])
	var from: Vector3 = _a
	var to: Vector3 = _b
	var u := _u
	if form == "curve":
		if _straight:                                    # as in number()
			var k := keys[0]
			return Vector3(k[0], k[1], k[2]) + Vector3(k[6], k[7], k[8]) / (times[1] - times[0]) * (_at - times[0])
		from = from.lerp(to, u * u * (3 - 2 * u)) + (1 - u) * (1 - u) * u * _out + (u - 1) * u * u * _in
	else:
		from = from.lerp(to, u)
	if _more:
		var first := keys[0]
		var last := keys[-1]
		return from + Vector3(last[0] - first[0], last[1] - first[1], last[2] - first[2]) * _more
	if times.size() == 1:
		_single = from
	return from


## From `from` with slope `out` to key q; u from 0 to 1.
func _place(from: Vector3, out: Vector3, q: PackedFloat32Array, u: float) -> Vector3:
	var to := Vector3(q[0], q[1], q[2])
	if form == "curve":
		return from.lerp(to, u * u * (3 - 2 * u)) + (1 - u) * (1 - u) * u * out + (u - 1) * u * u * Vector3(q[3], q[4], q[5])
	return from.lerp(to, u)


## Value of a track of turns. "double" has two turns in each key, mixed most in the middle; "uneven" goes faster and slower.
func turn(x: float) -> Quaternion:
	if _single != null:
		return _single
	_between(x)
	if _straight and (form == "double" or form == "short"):
		# CurveTurnSmooth_Value uses the first interval at both ends.
		# Packed reads beyond its array here. Use key zero safely with the original timing.
		_i = 0
		_j = 1
		_u = (x - times[0]) / maxf(times[1] - times[0], 0.0001)
	if form == "double":
		var k := keys[_i]
		var l := _goal()
		var r := _direct(_direct(_quat(k, 0), _quat(l, 0), _u), _direct(_quat(k, 4), _quat(l, 4), _u), 2 * _u * (1 - _u))      # Quat_ArcOfArcs
		if times.size() == 1:
			_single = r
		return _add_cycles(r) if _more else r
	if _i != _known_i or _j != _known_j:
		_known_i = _i
		_known_j = _j
		var p := _quat(keys[_i], 0)
		var q := _quat(_goal(), 0)
		if p.dot(q) < 0:
			q = -q
		_near = not p.dot(q) < 0.9995
		_a = p if _near else p.normalized()
		_b = q if _near else q.normalized()
	var u := _u
	if form == "uneven":
		if _ring and _j == times.size() - 1 and _i > 0:      # a slip of the original: the time of the first key is taken too, so the share goes below 0
			u *= (times[_j] - times[_i]) / (times[0] - times[_i])
		u = u * u * (3 - 2 * u) + (1 - u) * (1 - u) * u * keys[_i][5] + (u - 1) * u * u * _goal()[4]
	var a: Quaternion = _a
	var b: Quaternion = _b
	if _near:
		a = Quaternion(lerpf(a.x, b.x, u), lerpf(a.y, b.y, u), lerpf(a.z, b.z, u), lerpf(a.w, b.w, u)).normalized()
	else:
		a = a.slerpni(b, u)
	if times.size() == 1:
		_single = a
	if _more and form == "short":
		return _add_cycles(a)
	return a * _turned_on() if _more else a


## Packed and smooth curves add component deltas. The raw result can be non-unit.
func _add_cycles(q: Quaternion) -> Quaternion:
	return q + (_quat(keys[-1], 0) - _quat(keys[0], 0)) * float(_more)


var _put := 0                      # rounds the turn below is for
var _put_turn := Quaternion.IDENTITY  # what they put on

## Rule 5 of a turn: what is put on after _more rounds. The original doubles the turn of one round each time instead of adding it,
## 2 to the power of the rounds (CurveTurnLine_Value); for the whole circles that have this rule it comes to the same.
## Kept from round to round, as a room's clock never begins anew.
func _turned_on() -> Quaternion:
	if _put == _more:
		return _put_turn
	if _put == 0 or signi(_put) != signi(_more) or absi(_put) > absi(_more):
		_put = 0
		_put_turn = (_quat(keys[-1], 0) * _quat(keys[0], 0).inverse()).normalized()
		if _more < 0:
			_put_turn = _put_turn.inverse()
	for n in absi(_more - _put):
		_put_turn = (_put_turn * _put_turn).normalized()
	_put = _more
	return _put_turn


## Gliding in: from where it was to the first key; u from 0 to 1.
func place_in(from: Vector3, u: float) -> Vector3:
	if times.is_empty():
		return Vector3.ZERO
	return _place(from, Vector3.ZERO, keys[0], u)


## The same for a track of single numbers.
func number_in(from: float, u: float) -> float:
	if times.is_empty():
		return 0.0
	var k := keys[0]
	return lerpf(from, k[0], u * u * (3 - 2 * u)) + (u - 1) * u * u * k[1] if form == "curve" else lerpf(from, k[0], u)


## The same for turns.
func turn_in(from: Quaternion, u: float) -> Quaternion:
	if form == "uneven":
		u = u * u * (3 - 2 * u) + (u - 1) * u * u * keys[0][4]
	return _arc(from, _quat(keys[0], 0), u)


## Four numbers of a key from i on.
static func _quat(k: PackedFloat32Array, i: int) -> Quaternion:
	return Quaternion(k[i], k[i + 1], k[i + 2], k[i + 3])


## Between two turns the way their four numbers go, which may be the long way round (Quat_SlerpDirect 001e9a30; only turns with a second turn per key are made so).
## Straight when they are nearly the same or nearly opposite; between exact opposites there is nothing half way, then it stays with the first.
static func _direct(a: Quaternion, b: Quaternion, u: float) -> Quaternion:
	var near := a.dot(b)
	var first := 1 - u
	var second := u
	if absf(near) < 0.95:
		var wide := acos(near)
		first = sin(wide * first) / sin(wide)
		second = sin(wide * second) / sin(wide)
	var out := Quaternion(a.x * first + b.x * second, a.y * first + b.y * second, a.z * first + b.z * second, a.w * first + b.w * second)
	return out.normalized() if out.length_squared() > 1e-12 else a


## Nearly the same turn: straight, because Godot's own arc gives the first one back from 0.9999 on.
static func _arc(a: Quaternion, b: Quaternion, u: float) -> Quaternion:
	if a.dot(b) < 0:
		b = -b
	return a.normalized().slerpni(b.normalized(), u) if a.dot(b) < 0.9995 else Quaternion(lerpf(a.x, b.x, u), lerpf(a.y, b.y, u), lerpf(a.z, b.z, u), lerpf(a.w, b.w, u)).normalized()
