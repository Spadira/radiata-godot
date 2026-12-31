class_name PortShot
extends RefCounted
## The camera of the scenes: it stands where a script puts it, looks at a point or a person, and single values run along curves.
## Camera_SetCurve, Camera_StepCurves, Camera_StepTarget and commands 50 to 56 and 59 of the game (camera.md of radiata-decomp).

enum {PLACE, TARGET, ZOOM, ZOOM2, ROLL, ANGLE, LENS, FOCUS}

## One value of a camera flight over time, a curve through its keys.
class Bow:
	var times := PackedFloat32Array()  # rounds of the keys
	var keys: Array[Vector3] = []      # a single number is the x
	var slopes: Array[Vector3] = []  # how steeply it passes each key
	var straight := false  # no bow between the keys
	var time := 0.0  # rounds since it began

	## Value at time t; before the first and behind the last key it stands still.
	func at(t: float) -> Vector3:
		var last := times.size() - 1
		if t <= times[0]:
			return keys[0]
		if t >= times[last]:
			return keys[last]
		var i := clampi(times.bsearch(t, false) - 1, 0, last - 1)
		var u := (t - times[i]) / maxf(times[i + 1] - times[i], 0.001)
		if straight:
			return keys[i].lerp(keys[i + 1], u)
		return keys[i].lerp(keys[i + 1], u * u * (3 - 2 * u)) + slopes[i] * (1 - u) * (1 - u) * u + slopes[i + 1] * (u - 1) * u * u

	## Keys_SmoothVectors, Keys_SmoothNumbers
	func smooth(number: bool, open_start: bool, open_end: bool) -> void:
		var n := keys.size()
		slopes.resize(n)
		slopes.fill(Vector3.ZERO)
		if n < 3 or straight:
			return
		for i in range(0 if open_start else 1, n if open_end else n - 1):
			var before := keys[i - 1] if i else 3 * (keys[0] - keys[1]) + keys[2]
			var behind := keys[i + 1] if i < n - 1 else 3 * (keys[i] - keys[i - 1]) + keys[i - 2]
			var a := keys[i] - before
			var b := behind - keys[i]
			if number:
				slopes[i].x = (a.x * a.x + b.x * b.x) / (a.x + b.x) if a.x and b.x and a.x + b.x else 0.0
			elif a and b:
				slopes[i] = (a * b.length() + b * a.length()) / (a.length() + b.length())

## Something that swings along chosen axes (Swing_Step).
class Swing:
	var bits := 0                      # 1 2 4 axes, 8 half waves, 10h and 20h grow once a wave, 40h over when the size changes its sign, 80h begins at the full swing
	var left := 0.0                    # rounds, or waves
	var turn := 0.0  # where in the wave it is, radians
	var speed := 0.0  # radians a round
	var faster := 0.0  # added to it
	var size := 0.0  # how far it swings
	var more := 0.0  # added to it
	var chance := [0.0, 0.0]  # [how much, how often] an extra jolt comes
	var _side := 1.0  # of the next jolt
	var over := false  # it has come to rest

	## One round, or `rounds` of them in one step: how far off its place it is now along the chosen axes. When its time is up `over` is set.
	func step(rounds := 1.0) -> Vector3:
		var kind := bits >> 8 & 3
		if left <= 0:
			over = true
			return Vector3.ZERO
		var per := PI if bits & 8 else TAU
		var was := size
		turn += speed * rounds
		if turn > per:
			turn = fmod(turn, per)
			if bits & 0x10:
				speed += faster
			if bits & 0x20:
				size += more
			if kind == 1:
				left -= 1
		if not bits & 0x10:
			speed += faster * rounds
		if not bits & 0x20:
			size += more * rounds
		if kind == 0:
			left -= rounds
		if bits & 0x40 and (was < 0) != (size < 0):           # 0 counts as above it: only the sign is looked at (Swing_Step)
			left = 0
		if left == 0:
			return Vector3.ZERO
		var x := cos(turn) if bits & 0x80 else sin(turn)
		if chance[0] and randf() < chance[1]:
			x += chance[0] * randf() * _side
			_side = -_side
		x *= was
		return Vector3(x if bits & 1 else 0.0, x if bits & 2 else 0.0, x if bits & 4 else 0.0)

const EYE_SWINGS := 0              # what swings: the camera, what it looks at, the whole room (command 4a)
const TARGET_SWINGS := 1
const ROOM_SWINGS := 2

const WIDEST := 0.5                # the opening of the lens stays between these two whatever a scene orders: 36 scenes order less, which would blur up to six times more (Camera_SetCurve, Camera_Update)
const NARROWEST := 44.0

const OWN := "own"                 # name of the game's own camera, which stands in where a room has none of the wanted name; it sees 40 degrees (Camera_FindPart)
var shift := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]      # of the camera, of what it looks at, of the room; cm, heights grow downwards
var _swings := [[], [], []]
var on := false                    # false: the walking camera
var jumped := false                # it was somewhere else a round ago
var eye := Vector3.ZERO            # as in the game: cm, heights grow downwards
var target := Vector3.ZERO  # as eye
var numbers := [0.0, 0.0, 1.0, 1.0, 0.0, deg_to_rad(40), 0.0, 0.0]  # values by the list above; the angle in radians
var sharp := 10000.0                # distance a scene made sharp last; stays after it (+c of the camera's lead)
var camera := ""                    # which camera of the room is in use; none = still that of walking
var lenses := {}                   # name -> its angle in radians when it was last in use: another one is taken with an angle of its own, and it finds its own again
var follows := 0                   # whom it looks at
var beside := Vector3.INF          # offset in cm from him; without this only the turn would be followed, and what it looks at stays where a script put it (Follow_PlaceAxes, Follow_WorkOut)
var beside_turns := false          # the offset turns with him
var keeps := 0.0                    # so much of its own place it keeps in each round (Camera_SetTargetShare, the other way round)
var _keeps_to := [0.0, 0.0]        # where that goes, in so many rounds
var heights := Vector2(-INF, INF)  # least and greatest y of what it looks at, cm; y grows downwards
var _follow_left := 0.0            # below 0 = for ever
var ring: PortShotRing             # the camera of fights leads it; null = it does not
var limits: Array = [PortFight.BY_HAND[1], -PortFight.BY_HAND[1], PortFight.BY_HAND[2]]      # of its turn, as in PortShotRing
var hangs := false                 # its place counts from what it looks at (command 51 kind e)
var _from_target := Vector3.ZERO   # that place
var _flights := {}                 # PLACE or TARGET -> [PortTrack, moment, last moment, how fast, over and over]: a flight that lies in the room (Camera_PlayMotion)
var _curves := {}                  # value -> Bow


## Command 51 kind 1: the camera of fights leads, from where the camera is now. how: bits of PortShotRing.
func go_round(how: int) -> void:
	_curves.erase(PLACE)
	_curves.erase(TARGET)
	hangs = false
	ring = PortShotRing.around(eye, target, how, limits)


## Command 53: a flight that the room has for this camera, from one moment to another. again: it begins anew at 0, without an end.
func fly(which: int, track: PortTrack, from: float, to: float, speed: float, again: bool) -> void:
	if to <= 0:
		to = track.times[-1]
	if to > from:
		_flights[which] = [track, from, to, speed, again]


## One round of the flights (Camera_StepMotion).
func _step_flights() -> void:
	for which: int in _flights.keys():
		var f: Array = _flights[which]
		put(which, (f[0] as PortTrack).place(minf(f[1], f[2])))
		if f[1] >= f[2]:
			if f[4]:
				f[1] = 0.0
			else:
				_flights.erase(which)
		else:
			f[1] += f[3]


## Command 51 kind 0: nobody leads it any more, it stays where it is.
func stand() -> void:
	ring = null
	_flights.clear()
	_curves.erase(PLACE)
	_curves.erase(TARGET)


## Command 51 kinds e and f: its place counts from what it looks at, or from the room again. The numbers stay, so it is somewhere else at once.
func hang(yes: bool) -> void:
	if yes and not hangs:
		_from_target = eye
	hangs = yes


## A scene leads the camera from here on (commands 51 and 52). The first time it begins where the walking one was. Zoom and roll stay as they are: many scenes order them just before the new place.
func begin(from: PortRails) -> void:
	if not on:
		on = true
		eye = from.eye
		target = from.target
		camera = ""
		numbers[ANGLE] = deg_to_rad(from.view)


## Command 50: a camera of the room is chosen, the one in use or another. Zoom and roll, and what still moved them, begin anew (Camera_Choose).
## called: its name; another one brings its own angle. Empty = the one in use.
func take(from: PortRails, called := "") -> void:
	for which: int in [ZOOM2, ROLL]:
		_curves.erase(which)
	numbers[ZOOM2] = 1.0
	numbers[ROLL] = 0.0
	begin(from)
	if called and called != camera:
		if camera:
			lenses[camera] = numbers[ANGLE]
		camera = called
		numbers[ANGLE] = lenses.get(called, deg_to_rad(40.0 if called == OWN else from.angle_of(called)))


## Back to the walking camera. rounds: so long that one takes to come over from here, 0 = at once.
func leave(rails: PortRails = null, rounds := 0.0) -> void:
	if on and rails and rounds > 0:
		rails.come_from(eye, target, rad_to_deg(numbers[ANGLE]), rounds)
		_changes = rails
	else:
		jumped = true
	if on and camera:
		lenses[camera] = numbers[ANGLE]
	on = false
	ring = null
	hangs = false
	_curves.clear()
	_flights.clear()
	follow(0, 0)
	heights = Vector2(-INF, INF)
	numbers = [0.0, 0.0, 1.0, 1.0, 0.0, deg_to_rad(40), 0.0, 0.0]


## Commands 2a (kind 2), 4a and the like. which: EYE_SWINGS and so on; a: bits, length, speed, its change, strength, its change, two values for chance.
func shake(which: int, a: PackedInt64Array) -> void:
	var s := Swing.new()
	s.bits = int(a[0])
	s.left = PortScripts.real(int(a[1])) if s.bits >> 8 & 3 == 0 else float(PortScripts.signed(int(a[1]))) if s.bits >> 8 & 3 == 1 else 1.0
	s.speed = absf(PortScripts.real(int(a[2])))
	s.faster = PortScripts.real(int(a[3]))
	s.size = PortScripts.real(int(a[4]))
	s.more = PortScripts.real(int(a[5]))
	s.chance = [absf(PortScripts.real(int(a[6]))), absf(PortScripts.real(int(a[7])))]
	_swings[which].append(s)


## Ends all swings of the camera (0) or of what it looks at (1).
func still(which: int) -> void:
	_swings[which].clear()
	shift[which] = Vector3.ZERO


## Wait 5: what of the camera is under way. what: 1 curves or the walking camera coming over, 2 its swinging, 4 that of what it looks at.
func busy(what := 1) -> bool:
	return what & 1 and (not _flights.is_empty() or not _curves.is_empty() or ring != null and ring.busy() or _changes != null and _changes.changes()) or what & 2 and not _swings[EYE_SWINGS].is_empty() or what & 4 and not _swings[TARGET_SWINGS].is_empty()

var _changes: PortRails            # the walking camera, after it was told to come over


## What this value is; single numbers come as x.
func now(which: int) -> Vector3:
	return _from_target if which == PLACE and hangs else eye if which == PLACE else target if which == TARGET else Vector3(numbers[which], 0, 0)


## Sets a value of the list above, a single number as the x.
func put(which: int, x: Vector3) -> void:
	match which:
		PLACE:
			if hangs:
				_from_target = x
			else:
				eye = x
		TARGET: target = x
		LENS: numbers[LENS] = clampf(x.x, WIDEST, NARROWEST)
		_:
			numbers[which] = x.x
			if which == FOCUS:
				sharp = x.x


## Lets one value (PLACE to FOCUS) go along keys, or sets it at once if there is one key with time 0 (Camera_SetCurve). A target with a way of its own follows nobody any more.
## keys: [[value, time in rounds]]. how: 2 straight, 4 open start, 8 open end.
func run(which: int, how: int, keys: Array) -> void:
	_curves.erase(which)
	if not keys:
		return
	if keys.size() == 1 and keys[0][1] <= 0:
		put(which, keys[0][0])
		if which < 2:
			jumped = true
		return
	var c := Bow.new()
	if keys[0][1] > 0:
		c.times.append(0)
		c.keys.append(now(which))
	for k: Array in keys:
		c.times.append(k[1])
		c.keys.append(k[0])
	c.straight = how & 2 != 0
	c.smooth(which > 1, how & 4 != 0, how & 8 != 0)
	_curves[which] = c
	if which == TARGET:
		follow(0, 0)                                  # who is on a way of his own follows nobody (Camera_SetCurve)


## Whom the target follows and for how many rounds of 1/60 s: 0 = nobody, below 0 = for ever (command 55, Cmd55_CameraLook).
## By itself this moves nothing: only `beside` ties the place to him. With nobody the share goes back to "wholly his".
func follow(who: int, rounds: float) -> void:
	follows = who if rounds else 0
	_follow_left = rounds
	beside = Vector3.INF
	beside_turns = false
	if not rounds:
		keep(0, 0)


## How much of its own place the target keeps in each round, 0 (goes wholly to the one it follows) to 1 (stays); rounds = how long the change takes, 0 = at once (Camera_SetTargetShare).
func keep(part: float, rounds: float) -> void:
	_keeps_to = [part, rounds]
	if rounds <= 0:
		keeps = part


## All swings by one step of so many rounds; `shift` is how far off its place each of the three is then (Swings_Update).
func swing(rounds := 1.0) -> void:
	for i in shift.size():
		shift[i] = Vector3.ZERO
		if not _swings[i]:
			continue
		for s: Swing in _swings[i]:
			shift[i] += s.step(rounds)
		_swings[i] = _swings[i].filter(func(s: Swing) -> bool: return not s.over)


## One round of 1/60 s: shaking, following, the curves of single values, going round (Camera_Update).
## where_is(person, offset in cm, whether the offset turns with him) -> place, or an infinite one if he is not there.
func step(where_is: Callable) -> void:
	swing()
	if _keeps_to[1] > 0:
		keeps += (_keeps_to[0] - keeps) / _keeps_to[1]
		_keeps_to[1] -= 1
	if follows:
		if beside.is_finite():
			var p: Vector3 = where_is.call(follows, beside, beside_turns)
			if p.is_finite():
				target = p.lerp(target, keeps)
		if _follow_left > 0:
			_follow_left -= 1
			if _follow_left <= 0:
				follows = 0
	target.y = clampf(target.y, heights.x, heights.y)
	_step_flights()
	for which: int in _curves.keys():
		var c: Bow = _curves[which]
		c.time += 1
		put(which, c.at(c.time))
		if c.time >= c.times[-1]:
			_curves.erase(which)
	if ring:
		eye = ring.step(target)
	elif hangs:
		eye = target + _from_target


## Half the width of the picture at distance 1, for this shape of the window: 16:9 shows 1.333 times the angle.
func wide(shape: float) -> float:
	return tan(minf(numbers[ANGLE] / 2 * shape / (4.0 / 3.0), 1.5)) / maxf(numbers[ZOOM] * numbers[ZOOM2], 0.01)
