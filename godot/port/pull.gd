class_name PortPull
extends RefCounted
## A push that a script gives somebody, going with somebody else or with the camera, and a way straight towards the camera or off it (command 2a, ways 5, 4 and 8; Push_Step, Mover_UpdateFollow and
## Mover_StepDepth of the game).

const FREE := PI                   # an angle that does not matter
const NONE := Vector3(INF, INF, INF)  # no limit

static var view := Callable()      # gives the picture of the round before, as PortSight.view has it; [] = none yet

# the push, in his own axes
var pushed := false
var _speed := Vector3.ZERO  # centimetres a round
var _change := Vector3.ZERO  # added to it each round
var _lowest := -NONE  # it never gets below
var _highest := NONE  # nor above
var _far := 0.0                    # 0 = without end
var _way := Vector3.ZERO  # made so far

# going with somebody
var how := 0                       # 0 no, 1 always so far off, 2 at most so far, 3 on a spring, 4 a part of the way each picture
var whom := 0  # person he goes with
var with_camera := false           # it is the camera he goes with, not a person
var at_part := ""                  # the part of the other he goes with, "" = his place
var beside := Vector3.ZERO         # off that part, turned with it, cm; of the camera: to the right, down, ahead
var spot := Vector3.ZERO           # where he belongs, seen from the other
var aside := FREE                  # how far off that to the side, and up or down
var above := FREE  # how far off up or down
var pull := 0.05  # strength of the spring, or share of the way
var brake := 0.1  # of the spring
var _pull_to := 0.05               # what the pull glides to
var _pull_by := -1.0               # and by how much in each round; not above 0 = it is there at once
var _brake_to := 0.1               # the same for the brake
var _brake_by := -1.0
var own_way := false               # the way of his own movement counts too
var faces := false  # looks at the other
var _swing := Vector3.ZERO  # speed on the spring

# the way along the line from the camera through him: he grows or shrinks in the picture and stays where he is in it
var _deep := 0.0                   # rounds left, 0 = no such way, below 0 = without end
var _deeper := 0.0                 # cm a round, below 0 = towards the camera
var _nearest := 0.0                # cm before the camera, straight ahead
var _farthest := 0.0
var _gone_deep := 0.0              # made so far, also what the two limits have cut off
var _deep_from := NONE             # the place it is counted from, NONE = the one he has when it begins
var _deep_at := Vector3.ZERO       # where it has put him in the round before


## w: the values of the command behind the actor.
func push(w: PackedInt64Array) -> void:
	if pushed or w.size() < 4:
		return
	pushed = true
	_way = Vector3.ZERO
	_speed = _three(w, 1)
	_change = Vector3.ZERO
	_lowest = -NONE
	_highest = NONE
	_far = 0
	var k := 4
	var bits := int(w[0])
	if bits & 1 and k + 2 < w.size():
		_change = _three(w, k)
		k += 3
	if bits & 2 and k + 2 < w.size():
		_lowest = _three(w, k)
		k += 3
	if bits & 4 and k + 2 < w.size():
		_highest = _three(w, k)
		k += 3
	if bits & 8 and k < w.size():
		_far = PortScripts.real(int(w[k]))


## w behind the one who is followed; word: the first of the command; camera: he goes with the camera, and who does not count. A new order begins with the usual values, ff (hex) only changes those it
## brings (Mover_Follow, Mover_FollowCamera, Mover_ClearFollow). false = the part is named in a way that is not moved over (by the script's own).
func go_with(word: int, who: int, w: PackedInt64Array, camera := false) -> bool:
	var act := word & 255
	var bits := word >> 16
	var k := 0
	if act != 255:
		how = act
		whom = who
		with_camera = camera
		_swing = Vector3.ZERO
		spot = Vector3.ZERO
		aside = FREE
		above = FREE
		pull = 0.05
		brake = 0.1
		_pull_to = pull
		_pull_by = -1.0
		_brake_to = brake
		_brake_by = -1.0
		own_way = false
	var good := bits >> 2 & 3 < 2
	if act != 255:
		at_part = ""
		beside = Vector3.ZERO
	if bits >> 2 & 3 == 1:
		at_part = PortPeople._name(w.slice(k))
		k += 4
	if bits & 0x10:
		beside = _three(w, k)
		k += 3
	if bits & 0x20:
		aside = _angle(w, k, aside)
		k += 1
	if bits & 0x40:
		above = _angle(w, k, above)
		k += 1
	if bits & 0x80:
		_pull_to = _one(w, k)
		_pull_by = -1.0
		k += 1
	if bits & 0x400:
		_pull_by = _one(w, k)
		k += 1
	if bits & 0x100:
		_brake_to = _one(w, k)
		_brake_by = -1.0
		k += 1
	if bits & 0x800:
		_brake_by = _one(w, k)
		k += 1
	if bits & 0x200 and k + 2 < w.size():
		spot = _three(w, k)
	match bits >> 12 & 3:
		1: faces = false
		2: faces = true
	match bits >> 14 & 3:
		1: own_way = false
		2: own_way = true
	return good


## w: time in rounds (below 0 = without end, 0 = the one that runs is over), cm a round, nearest and farthest (Mover_StartDepth 0029a950). One that runs is replaced.
func go_deep(w: PackedInt64Array) -> void:
	_deep = _one(w, 0)
	_deeper = _one(w, 1)
	_nearest = _one(w, 2)
	_farthest = _one(w, 3)
	_gone_deep = 0
	_deep_from = NONE


## One round. gone: way of his own movement, of: person -> PortActor or null. The push first, then going with somebody, and the way from the camera last, as Mover_Update has them.
func step(a: PortActor, gone: Vector3, of: Callable) -> void:
	if pushed:
		_push(a)
	if how:
		_follow(a, gone, of)
	if _deep:
		_step_deep(a)


## Keeps him within the angles and at the distance, the way `how` says. Whoever he goes with is gone: it is over.
func _follow(a: PortActor, gone: Vector3, of: Callable) -> void:
	var frame: Variant = _camera() if with_camera else _frame_of(of.call(whom))
	if frame == null:
		if not with_camera:                              # no picture yet: he waits for the first one
			how = 0
		return
	pull = _eased(pull, _pull_to, _pull_by)
	brake = _eased(brake, _brake_to, _brake_by)
	var cur := a.at
	if own_way:
		cur += gone.rotated(Vector3.UP, a.heading)
	var goal: Vector3 = frame * beside
	var there: Vector3 = frame * spot                    # both from the one he goes with: the angles are those from here to the goal
	var yaw := _side(goal, cur)
	if aside < FREE:
		yaw = _within(_side(goal, there), yaw, aside)
	var pitch := _up(goal, cur)
	if above < FREE:
		pitch = _within(_up(goal, there), pitch, above)
	var far := spot.length()
	if how == 2:
		far = minf(cur.distance_to(goal), far)
	var to := goal - Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * far
	if how == 3:
		_swing += (to - cur) * pull - _swing * brake
		to = cur + _swing
	elif how == 4:
		to = cur + (to - cur) * pull
	a.at = to
	if faces and not with_camera:                        # with the camera the original looks at a part of the room, which no script names
		a.turn_to(_side(goal, to), -1)


## One round nearer to a goal. Slip of the original: it only glides upwards, a smaller goal is there at once (Mover_UpdateFollow).
static func _eased(now: float, to: float, by: float) -> float:
	return now + by if by > 0 and by < to - now else to


## Where the other is and how he is turned, or the part of him that is named, in the game's axes and centimetres. null = he is not there.
func _frame_of(other: PortActor) -> Variant:
	if not other:
		return null
	var n := other.moves.numbered(at_part) if at_part else -1
	if n < 0 or n >= other._is.size():
		return Transform3D(Basis(Vector3.UP, other.heading), other.at)
	other.posed()
	return _turned(other._is[n].orthonormalized())


## The camera of the round before: its axes point to the right, down and ahead. null = there was no picture yet.
static func _camera() -> Variant:
	var v: Array = view.call() if view.is_valid() else []
	if not v:
		return null
	var ahead: Vector3 = (v[1] - v[0] + Vector3(0.0001, 0, 0)).normalized()      # straight down has no side
	return _turned(Transform3D(Basis.looking_at(ahead).rotated(ahead, -float(v[3])), v[0]))


## A place and turn of Godot's room (metres, up is up) in the game's axes (centimetres, down is up). Its own axes are turned the same way.
static func _turned(t: Transform3D) -> Transform3D:
	var over := Basis.from_scale(Vector3(1, -1, -1))
	return Transform3D(over * t.basis * over, over * t.origin * 100)


## One round of the way along the line from the camera through him (Mover_StepDepth 0029bd20): his distance straight ahead of it changes, his place in the picture does not. As long as nobody else moves
## him it is counted from where it began: he is then on the line from the camera of now through that place. Whoever is moved meanwhile goes on from there, with all of the way so far on top.
func _step_deep(a: PortActor) -> void:
	if _deep_from == NONE or absf(a.at.length_squared() - _deep_at.length_squared()) >= 1e-4:
		_deep_from = a.at
	var frame: Variant = _camera()
	if frame == null:
		return
	var eye: Vector3 = frame.origin
	var far := (_deep_from - eye).dot(frame.basis.z)
	_gone_deep += _deeper
	if far:
		a.at = eye + (_deep_from - eye) * (minf(maxf(far + _gone_deep, _nearest), _farthest) / far)
	_deep_at = a.at
	if _deep > 0:
		_deep = maxf(_deep - 1, 0)


## The push goes on until its way is made.
func _push(a: PortActor) -> void:
	if _far > 0 and _way.length() >= _far:
		pushed = false
		return
	_speed = (_speed + _change).min(_highest).max(_lowest)
	_way += _speed
	a.at += _speed.rotated(Vector3.UP, a.heading)


## Heading from one place to another.
static func _side(to: Vector3, from: Vector3) -> float:
	return atan2(to.x - from.x, to.z - from.z)


## Angle up or down, y downwards.
static func _up(to: Vector3, from: Vector3) -> float:
	return atan2(to.y - from.y, Vector2(to.x - from.x, to.z - from.z).length())


## b, but not farther from a than that.
static func _within(a: float, b: float, most: float) -> float:
	return a if most <= 0 else a + clampf(wrapf(b - a, -PI, PI), -most, most)


## Word k as a number with a point; 0 when the command is shorter.
static func _one(w: PackedInt64Array, k: int) -> float:
	return PortScripts.real(int(w[k])) if k < w.size() else 0.0


## Word k, or the old value when it is below 0.
static func _angle(w: PackedInt64Array, k: int, old: float) -> float:
	return _one(w, k) if _one(w, k) >= 0 else old


## Three words from k on.
static func _three(w: PackedInt64Array, k: int) -> Vector3:
	return Vector3(_one(w, k), _one(w, k + 1), _one(w, k + 2))
