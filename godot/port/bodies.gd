class_name PortBodies
extends RefCounted
## Nobody walks through anybody: Body_PushOut of the game. Seen from above a body is round or a rectangle, and it has a height.

const AIR := 0.2                   # cm left between two round bodies after a push

var shapes := {}                   # person, and copies of him that wear something (number | copy << 16; ask with of()) -> what tools/export_people.py found: kind, x, z, radius, wide, deep, high, talk
var creatures := {}                # creature -> the same with its feet, only for what its steps leave (battle/feet.json, tools/export_fighter_feet.py)
var _bits := {}                    # number -> number of the clothes -> [bits of the body, heights count from the ground] (tools/export_body_bits.py)
var _by_clothes := {}              # number -> number of the clothes -> his shape in them, only where it differs (tools/export_clothes_bodies.py)
var _first := {}                   # person -> his shape in his first clothes, once he has had others on
var _turning := {}                 # number -> number of the clothes -> [radians a round when he turns at his own speed, radians from which he does not walk on] (tools/export_turning.py)
var _shoes := {}                   # person -> number of his clothes -> [makes steps, kind of shoe, silent], only where they differ (tools/export_shoes.py)


## Reads the shapes of all bodies, person -> what the exporter found in the file of the figure.
static func open(data: String) -> PortBodies:
	var b := PortBodies.new()
	var other := data.path_join("scripts/shoes.json")
	if FileAccess.file_exists(other):
		b._shoes = JSON.parse_string(FileAccess.get_file_as_string(other))
	other = data.path_join("scripts/body_bits.json")
	if FileAccess.file_exists(other):
		b._bits = PortKnown.take(other)
	other = data.path_join("scripts/clothes_bodies.json")
	if FileAccess.file_exists(other):
		b._by_clothes = PortKnown.take(other)
	other = data.path_join("scripts/turning.json")
	if FileAccess.file_exists(other):
		b._turning = PortKnown.take(other)
	var path := data.path_join("scripts/bodies.json")
	if FileAccess.file_exists(path):
		var all: Dictionary = PortKnown.take(path)
		for k: String in all:
			b.shapes[int(k)] = all[k]
	path = data.path_join("battle/feet.json")
	if FileAccess.file_exists(path):
		var more: Dictionary = PortKnown.json(path)
		for k: String in more:
			b.creatures[int(k)] = more[k]
	return b


## The body of somebody or of a copy of him, {} = nothing is known. Each has his own in the original (Actor_SetUpParts); a copy that never got one has that of the person.
func of(who: int) -> Dictionary:
	return shapes.get(who, shapes.get(who & 0xffff, {}))


## The body and the feet by which somebody's steps, rings and splashes are made (Steps_Update): {} = nothing is known, he leaves nothing.
func treading(who: int) -> Dictionary:
	var s := of(who)
	return s if s.has("feet") else creatures.get(who & 0xffff, {})


## How somebody takes part in the room before a script says otherwise (Actor_SetUpParts): [bits of the body, does his height count from the ground]. Clothes that are not
## listed are like the first. [] = nothing is known of the figure.
func bits_of(who: int, clothes: int) -> Array:
	var all: Dictionary = _bits.get(str(who & 0xffff), {})
	return all.get(str(clothes), all.values()[0]) if all else []


## How somebody turns (values +c and +10 of his figure): [radians in 1/60 s at his own speed, radians left to turn from which he does not walk on]. Clothes that are not
## listed are like the first. [] = nothing is known: he never stops for it.
func turning_of(who: int, clothes: int) -> Array:
	var all: Dictionary = _turning.get(str(who & 0xffff), {})
	return all.get(str(clothes), all.values()[0]) if all else []


const LENS := {"kind": 1, "x": 0, "z": 0, "radius": 50.0, "wide": 50.0, "deep": 50.0, "high": 100.0}      # the camera's own body

## Does the camera stand in this body? eye: where it is; its own body reaches half its height below and above it (CameraFade_Update).
func holds_camera(who: int, at: Vector3, heading: float, eye: Vector3) -> bool:
	return round_camera(of(who), at, heading, eye)


## The same for a shape that is not in the list of the people, such as that of a creature.
static func round_camera(s: Dictionary, at: Vector3, heading: float, eye: Vector3) -> bool:
	return s.has("kind") and _out(LENS, eye + Vector3(0, LENS["high"] / 2, 0), 0, s, _middle(s, at, heading), heading) != Vector3.ZERO


## What his steps sound like: [makes steps, kind of shoe, silent], [] = nobody knows him. figure: name of the figure he has on, as 1083_3; some have other shoes in other clothes.
func shoes(person: int, figure: String) -> Array:
	var clothes := str(1 + 2 * figure.get_slice("_", 1).to_int() if figure.contains("_") else 1)
	return _shoes.get(str(person), {}).get(clothes, treading(person).get("feet", []))


## The middle of a body in the room: the shape may lie beside the place of its owner, and turns with him.
static func _middle(s: Dictionary, at: Vector3, heading: float) -> Vector3:
	return at + Vector3(s["x"], 0, s["z"]).rotated(Vector3.UP, heading)


## Somebody puts these clothes on: the shape he is bumped into with stands in the file of the figure he wears, not with the person (Actor_SetUpParts). Clothes that are not listed
## have the shape of the first. A copy gets one of its own: in 654.9 the dragon is already there while the man he comes from still talks. What a script had made of his size is over.
func dress(who: int, clothes: int) -> void:
	size_of(who, 0, 0, 0)
	var person := who & 0xffff
	var all: Dictionary = _by_clothes.get(str(person), {})
	if all:
		if not _first.has(person):
			_first[person] = _own.get(person, shapes.get(person, {}))
		shapes[who] = all.get(str(clothes), _first[person])
	elif who != person and shapes.has(person):
		shapes[who] = _own.get(person, shapes[person])


## A script gives a body another size (command 31, bit 1000): half sides and radius in cm; radius 0 = the one of his figure again, which he has whenever he comes anew.
func size_of(who: int, wide: float, deep: float, radius: float) -> void:
	if _own.has(who):
		shapes[who] = _own[who]
		_own.erase(who)
	if radius > 0 and of(who).has("radius"):
		_own[who] = of(who)
		shapes[who] = of(who).merged({radius = radius, wide = wide, deep = deep}, true)

var _own := {}                     # person or copy -> the shape of his figure, while a script has given him another size


## Which way out by the touched sides of a rectangle (bits: front, left, back, right), counted from its turn; -1 = no clear side. Table Body_PushAngles.
const WAYS := [-1.0, 1.5707964, 3.1415927, 2.3561945, 4.712389, -1.0, 3.9269907, 3.1415927, 0.0, 0.7853982, -1.0, 1.5707964, 5.497787, 0.0, 4.712389, -1.0]


## The corners of a turned rectangle from above, x and z (Body_Corners).
static func _corners(s: Dictionary, at: Vector2, turned: float) -> PackedVector2Array:
	var u := Vector2(cos(turned), -sin(turned)) * float(s["wide"])
	var v := Vector2(sin(turned), cos(turned)) * float(s["deep"])
	return PackedVector2Array([at + u + v, at - u + v, at - u - v, at + u - v])


## Where two stretches cross; INF = they do not, or only touch with an end (Line_MeetsLine).
static func _cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Vector2:
	var u := b - a
	var v := d - c
	if u.cross(c - a) * u.cross(d - a) >= 0 or v.cross(a - c) * v.cross(b - c) >= 0:
		return Vector2.INF
	return a + u * (v.cross(a - c) / u.cross(v))


## Where a stretch comes into a circle, or leaves it if it begins inside (Line_MeetsCircle, with its slip: the line through the point is mirrored, not turned).
static func _into(a: Vector2, b: Vector2, middle: Vector2, r: float) -> Vector2:
	var d := b - a
	var e := a - middle
	var from := a
	if e.length_squared() < r * r:
		e = b - middle
		if e.length_squared() < r * r:
			return Vector2.INF
		from = b
		d = -d
	var q := d.length_squared()
	var h := 2 * d.dot(e)
	var t := h * h - 4 * q * (e.length_squared() - r * r)
	if t < 0 or q == 0:
		return Vector2.INF
	var p := from + d * ((-h - sqrt(t)) / (2 * q))
	var side := Vector2(d.y, d.x)
	return p if _cross(a, b, p + side, p - side).is_finite() else Vector2.INF


## Is this place inside the rectangle? Its border counts as inside (Quad_Contains).
static func _holds(q: PackedVector2Array, p: Vector2) -> bool:
	for i in 4:
		if (q[(i + 1) & 3] - q[i]).cross(p - q[i]) < 0:
			return false
	return true


## Two shapes, one of them a rectangle: the way out of the other, or zero if they do not touch. No clear depth: one centimetre (Body_PushShapes).
static func _out_of(s: Dictionary, a: Vector2, turned: float, o: Dictionary, b: Vector2, its: float) -> Vector2:
	var round_ := int(s["kind"]) == 1
	var round_o := int(o["kind"]) == 1
	var r: float = s["radius"]
	var r_o: float = o["radius"]
	var qa := PackedVector2Array() if round_ else _corners(s, a, turned)
	var qb := PackedVector2Array() if round_o else _corners(o, b, its)
	var mask := 0                                            # which sides of the rectangle are touched (of b, if both are)
	for i in 4:
		if round_:
			mask |= int(_into(qb[i], qb[(i + 1) & 3], a, r).is_finite()) << i
		elif round_o:
			mask |= int(_into(qa[i], qa[(i + 1) & 3], b, r_o).is_finite()) << i
		else:
			for j in 4:
				mask |= int(_cross(qa[i], qa[(i + 1) & 3], qb[j], qb[(j + 1) & 3]).is_finite()) << j
	if not mask and (not round_ and _holds(qa, b) or not round_o and _holds(qb, a)):      # one lies in the other
		mask = 15
	if not mask:
		return Vector2.ZERO
	var d := a - b                                           # which way, and at least as far as it can take
	if WAYS[mask] >= 0:
		d = Vector2.from_angle(WAYS[mask] - (turned if round_o and not round_ else its)) * 2 * r_o
	var push := Vector2.ZERO
	if not round_ and not round_o:
		for i in 4:
			for j in 4:
				var h := _cross(qa[i], qa[i] + d, qb[j], qb[(j + 1) & 3]) - qa[i]
				if h.is_finite() and h.length_squared() > push.length_squared():
					push = h
				h = qb[i] - _cross(qb[i], qb[i] - d, qa[j], qa[(j + 1) & 3])
				if h.is_finite() and h.length_squared() > push.length_squared():
					push = h
	elif round_:
		for i in 4:
			var e := a + (qb[(i + 2) & 3] - qb[(i + 1) & 3]) * r
			var h := _cross(e, a, qb[i], qb[(i + 1) & 3])
			if h.is_finite():
				push = h - _into(e, a, a, r)
				break
		if not push:
			for i in 4:
				if a.distance_squared_to(qb[i]) <= r * r:
					var h := qb[i] - _into(qb[i] - d, qb[i], a, r)
					if h.is_finite() and h.length_squared() > push.length_squared():
						push = h
	else:
		for i in 4:
			var h := _into(b + (qa[(i + 2) & 3] - qa[(i + 1) & 3]) * r_o, b, b, r_o)
			if h.is_finite():
				var k := h - _cross(h + (b - h) * r, h, qa[i], qa[(i + 1) & 3])
				if k.is_finite() and (not push or k.length_squared() < push.length_squared()):
					push = k
		if not push:
			for i in 4:
				if b.distance_squared_to(qa[i]) <= r_o * r_o:
					var h := _into(qa[i] - d, qa[i], b, r_o) - qa[i]
					if h.is_finite() and h.length_squared() > push.length_squared():
						push = h
	if not push.is_finite():
		push = Vector2.ZERO
	return push * (1 + 0.04 / push.length()) if push else d.normalized() if d else Vector2(0, 1)


## The way out of one other body for somebody at this place, or zero if they do not touch.
static func _out(s: Dictionary, at: Vector3, turned: float, o: Dictionary, there: Vector3, its: float) -> Vector3:
	if at.y - s["high"] >= there.y or at.y <= there.y - o["high"]:
		return Vector3.ZERO
	var d := Vector2(at.x - there.x, at.z - there.z)
	var r: float = s["radius"] + o["radius"]                 # of a rectangle: the circle around it
	var far := d.length()
	if far >= r:
		return Vector3.ZERO
	if int(o["kind"]) == 1 and int(s["kind"]) == 1:
		if far == 0:
			return Vector3(0, 0, 0.001)                      # as in the original there is no way out of the very middle
		d *= (r + AIR - far) / far
	else:
		d = _out_of(s, Vector2(at.x, at.z), turned, o, Vector2(there.x, there.z), its)
	return Vector3(d.x, 0, d.y)


## The step from one place to another, changed so that nobody is touched. others: [person, place, heading] each. Returns [new place, person in the way or 0,
## person touched, also one he walks out of].
## Who stands in somebody already may walk out; that is asked with the way he looked before this round.
func step(person: int, from: Vector3, to: Vector3, heading: float, slides: bool, others: Array, looked := INF) -> Array:
	var s := of(person)
	if not s.has("radius"):
		return [to, 0, 0]
	var before := heading if looked == INF else looked
	var inside := _touched(s, _middle(s, from, before), others, before)
	if inside[0]:
		return [to, 0, inside[0]]
	var hit := _touched(s, _middle(s, to, heading), others, heading)
	if not hit[0]:
		return [to, 0, 0]
	if slides:
		var beside: Vector3 = to + hit[1]
		if not _touched(s, _middle(s, beside, heading), others, heading)[0]:
			return [beside, hit[0], hit[0]]
	return [Vector3(from.x, to.y, from.z), hit[0], hit[0]]


## The first of the others whom this shape touches there: [person or 0, the way out of him]. own: how the shape is turned (Body_FindTouch, in the order given).
func _touched(s: Dictionary, at: Vector3, others: Array, own: float) -> Array:
	for o: Array in others:
		var shape := of(o[0])
		if shape.has("radius"):
			var out := _out(s, at, own, shape, _middle(shape, o[1], o[2]), o[2])
			if out:
				return [o[0], out]
	return [0, Vector3.ZERO]
