class_name PortShotRing
extends RefCounted
## The camera of fights when a script uses it (command 51 kind 1): it stands on a circle round what it looks at and goes with it. Used for a slow round about two people talking, and for falls into the depth.
## BattleCamera_Take, BattleCamera_Push and BattleCamera_Update of the game (camera.md of radiata-decomp). Its walls and the player's stick are not here: no script of the story asks for them.

const FROM_ROOM := 1               # bit: the height counts from the room's zero, not from the target

var bits := 0
var angle := 0.0                   # where it stands on the circle, radians; 0 = towards larger z
var speed := 0.0                   # of the turn, radians in 1/60 s
var far := 0.0                     # radius in cm
var high := 0.0                    # above (below 0) the target or the room's zero, cm
var limits: Array                  # largest speed, largest the other way (below 0), loss of speed in each 1/60 s
var _goal := INF                   # angle it turns to by itself
var _pushed := false               # in this round: then it does not slow down
var _brakes := false               # near enough to its goal: it gets no more pushes and rolls out onto it
var _runs := {}                    # &"far", &"high" -> [from, to, time, length in 1/60 s]


## Begins where the camera is now.
static func around(eye: Vector3, target: Vector3, how: int, limits_: Array) -> PortShotRing:
	var r := PortShotRing.new()
	r.bits = how
	r.limits = limits_
	r.angle = fposmod(atan2(eye.x - target.x, eye.z - target.z), TAU)
	r.far = Vector2(eye.x - target.x, eye.z - target.z).length()
	r.high = eye.y - (0.0 if how & FROM_ROOM else target.y)
	return r


## Gives it speed, up to the limits. A push with loss 0 turns it for ever.
func push(by: float) -> void:
	speed = clampf(speed + by, limits[1], limits[0])
	_pushed = true


## To this angle, at once or by itself the shorter way (then half a degree more speed in a round at most).
func turn_to(to: float, at_once: bool) -> void:
	if at_once:
		angle = fposmod(to, TAU)
		speed = 0
		_goal = INF
	elif absf(angle_difference(angle, to)) > HALF_DEGREE:
		_goal = to
		_brakes = false

const HALF_DEGREE := 0.008726646


## which: &"far" or &"high"; time in 1/60 s, 0 = at once.
func change(which: StringName, to: float, time: float) -> void:
	_runs.erase(which)
	if time <= 0:
		set(which, to)
	else:
		_runs[which] = [get(which), to, 0.0, time]


## One round of 1/60 s. Gives the place of the camera. The turn to a goal is that of the fight's own camera (PortFight._turn; BattleCamera_Update 002c0b20).
func step(target: Vector3) -> Vector3:
	for which: StringName in _runs.keys():
		var x: Array = _runs[which]
		x[2] += 1
		set(which, lerpf(x[0], x[1], smoothstep(0, 1, x[2] / x[3])))
		if x[2] >= x[3]:
			_runs.erase(which)
	if is_finite(_goal) and not _brakes:
		var off := angle_difference(angle, _goal)
		var rolls: float = speed * speed / limits[2] * 0.5 if limits[2] > 0 else 0.0      # so far it still goes when it slows down now
		if limits[2] > 0 and absf(off) <= rolls:                        # so fast that the brake ends at the goal
			speed = signf(off) * sqrt(2 * absf(off) * limits[2])
			_brakes = true
		elif absf(off) < HALF_DEGREE:
			turn_to(_goal, true)
		else:
			push(signf(off) * minf(HALF_DEGREE, absf(off) - rolls))
	if speed:
		var before := angle_difference(angle, _goal) if is_finite(_goal) else INF
		angle = fposmod(angle + speed, TAU)
		if is_finite(_goal):
			var after := angle_difference(angle, _goal)
			if absf(after) < PI / 2 and (not before or not after or (before > 0) != (after > 0)):      # there, or past it
				turn_to(_goal, true)
	if limits[2] and not _pushed:
		speed = move_toward(speed, 0, limits[2])
		if not speed and is_finite(_goal):
			turn_to(_goal, true)
	_pushed = false
	return Vector3(target.x + sin(angle) * far, high + (0.0 if bits & FROM_ROOM else target.y), target.z + cos(angle) * far)


## Is it still on its way somewhere? A turn without a goal does not count.
func busy() -> bool:
	return is_finite(_goal) or not _runs.is_empty()
