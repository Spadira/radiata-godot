class_name PortFace
extends RefCounted
## Head, eyes and face of one figure: he looks at somebody, blinks, changes his expression and moves his mouth while he talks.
## Head_Update, Head_TurnNeck, Eyes_Update and Face_Update of the game (actors.md of radiata-decomp). Its numbers come out of the figure's file (data/scripts/heads.json).

const LONG := INF                  # a shape stays until told otherwise
const LIDS := 5                    # the usual shape for blinking; 4 and 6 are two other ways to close the eyes
const MOUTHS := [2, 4, 8, 6, 10, 12, 14]      # which shapes the mouth uses, a bit for each

## One shape of the face (a lid, an eyebrow, a form of the mouth) and how it goes to its goal and back.
class Shape:
	var now := 0.0                 # percent
	var rest := 0.0  # percent it goes back to
	var goal := 0.0  # percent it goes to
	var hold := 0.0                # rounds it stays at the goal
	var speed := 0.0               # 0 = at rest
	var going := false             # on its way to the goal

	## Goes to goal_ with speed_ percent a round, stays hold_ rounds, then goes back to rest_ (below 0: to where it is now).
	func start(goal_: float, speed_: float, hold_: float, rest_ := -1.0) -> void:
		if rest_ >= 0:
			rest = rest_
		elif speed == 0:
			rest = now
		speed = speed_ if now <= goal_ else -speed_
		goal = goal_
		hold = hold_
		going = true

	## On its way back now, wherever it is.
	func back(speed_: float) -> void:
		if speed:
			hold = 0
			if going:
				speed = -speed_ if speed > 0 else speed_

	## Ends a hold that has no end.
	func let_go() -> void:
		if hold == LONG:
			hold = 0

	## One round: towards the goal, hold, back to the rest.
	func step() -> void:
		if not speed:
			return
		if now == goal and hold != LONG:
			hold = maxf(hold - 1, 0)
		if now == goal and hold:
			return
		going = false
		now += speed
		var up := rest < goal
		if (speed > 0) == up:
			if now < goal if up else now > goal:
				going = true
			else:
				now = goal
				speed = -speed
		elif now <= rest if up else now >= rest:
			now = rest
			speed = 0

static var _all := {}              # number of the file -> its values

var talks := false                 # his words are being written
var fights := false                # he is in a fight: the original shows that in 30 pictures a second, and the eyes go a fixed way in each (Eyes_Step)
var x := 0.0                       # the head: down
var y := 0.0                       # the head: sideways, as headings grow
var _of := {}  # this figure's numbers
var _look := -1                    # the node the head looks from
var _neck: Array[int] = []  # bones that share the turn, from the head downwards
var _wish := Vector2.ZERO          # where he would like to look
var _to := Vector2.ZERO            # what his neck allows of it
var _from := Vector2.ZERO  # turn at the beginning of the glide, radians
var _goal := Vector2.ZERO  # and at its end
const TURNS := 15.0                # rounds the head takes to a new goal
var _gone := Vector2(TURNS, TURNS) # rounds since it set out, for down and for sideways
var _glides := true  # in a quarter of a second, else at once
var _aside := Vector2.ZERO  # angles a script adds
var _target := Callable()          # gives the place he looks at
var _left := 0.0                   # rounds he keeps following it
var _eye := Vector2.ZERO  # how far the eyes are slid
var _eye_goal := Vector2.ZERO  # where to
var _eye_speed := Vector2.ZERO  # by how much each round
var _eye_mode := 0  # 0 still, 1 wander, 2 dart about, 3 ahead of the head
var _eye_before := 0  # the mode before 3
var _quarter := 0  # which quarter of the picture the eyes are cut from
var _eyes_moved := false  # has to be shown
var _mesh := -1  # node with the face
var _shapes := {}                  # number of the shape -> Shape
var _nodes := {}                   # number of the shape -> node
var _films := {}                   # number of the shape -> PortPictures.Moving, for a face with pictures in the place of a shape
var _expression := 0  # number of the one he wears
var _next := -1  # the one that comes, -1 = none
var _lids := LIDS  # shape that closes the eyes
var _lid_goal := 100.0  # how far they close, percent
var _lid_speed := 20.0  # percent a round
var _shut := false  # they stay closed
var _no_blink := false  # not by chance
var _blink := 0.0  # rounds until he blinks
var _mouth := 6  # which shapes it uses just now, a bit each
var _mouth_held := false  # does not move
var _mouth_open := false  # ordered by the table of the voice
var _mouth_goes := false  # moves without words, too
var _mouth_time := 0.0  # rounds until the next shape
var _mouth_least := 9  # rounds a shape takes at least
var _mouth_more := 5  # and up to so many more by chance


## file: of the figure, moves: its bones, figure: may be null when nothing is shown. null = this figure has no head that turns.
static func open(data: String, file: String, moves: PortMoves, figure: Person) -> PortFace:
	if not _all:
		var path := data.path_join("scripts/heads.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {"": {}}
	var of: Dictionary = _all.get(file, _all.get(file.get_slice("_", 0), {}))      # each figure has its own values (Actor_SetUpParts); clothes without a table of their own have those of the first
	if not of:
		return null
	var f := PortFace.new()
	f._of = of
	f._look = moves.numbered("LOOK")
	var n := f._look
	for i in of["neck"].size():
		n = moves.parent[n] if n >= 0 else -1
		if n < 0:
			break
		f._neck.append(n)
	f._mesh = moves.numbered("MorphObject")
	if of["face"] and figure:
		f._nodes = figure.face_shapes(f._mesh)
		for k: int in f._nodes:
			f._shapes[k] = Shape.new()
		f._films = PortPictures.of_face(data, file, figure)
		for k: int in f._films:                          # a film goes before a shape
			f._shapes[k] = Shape.new()
			f._nodes.erase(k)
		f._roll()
		f._next = 0
	return f


# ---- the head

## Angles, down and sideways (radians); glide = in a quarter of a second, not at once.
func turn(to: Vector2, glide: bool) -> void:
	_target = Callable()
	_wish = to
	_to = to
	_glides = glide


## where: gives the place he looks at, for so many rounds; below 0 = for ever.
func look(where: Callable, glide: bool, rounds: float) -> void:
	_target = where
	_left = INF if rounds < 0 else rounds
	_glides = glide


## Angles added to where he looks.
func aside(by: Vector2) -> void:
	_aside = by


## Looks straight ahead again.
func straight(glide := true) -> void:
	turn(Vector2.ZERO, glide)


## Does his neck turn sideways about the axis z instead of x (bit 4 of +a in the values of the figure)? So with 24 figures: 123, 207, 216 to 232 but 218, 237, 247, 253, 254, 266 and 1123. Blaze_PlaceFlames asks for it.
func turns_about_z() -> bool:
	return int(_of["about_z"]) != 0


## Works out the angles to the place he looks at. Farther than 160 degrees to the side is behind him: he keeps the last ones. _to is what his neck allows, the eyes take over the rest.
func _find(eye: Vector3, heading: float) -> void:
	if _left <= 0:
		return
	_left -= 1
	var at: Vector3 = _target.call()
	if at == Vector3.INF:
		_wish = Vector2.ZERO
		_to = Vector2.ZERO
		return
	var d := at - eye
	var side := wrapf(atan2(d.x, d.z) - heading, -PI, PI)
	if absf(side) > deg_to_rad(160):
		return
	_wish = Vector2(atan2(d.y, Vector2(d.x, d.z).length()), side) + _aside        # heights grow downwards
	_to = Vector2(clampf(_wish.x, _of["up"], _of["down"]), clampf(_wish.y, -_of["side"], _of["side"]))


## Turns the neck in a pose that is ready; the turns come back so that they can be put back.
func bend(moves: PortMoves, eye: Vector3, heading: float) -> Dictionary:
	if _target.is_valid():
		_find(eye, heading)
	if not _glides:                                      # only once: the next goal is glided to again
		_glides = true
		_goal = _to
		_from = _to
		_gone = Vector2(TURNS, TURNS)
		x = _to.x
		y = _to.y
	else:
		var now := Vector2(x, y)
		for k in 2:                                      # down and sideways each for itself; first the angle, then the time (Head_Update)
			if absf(_goal[k] - _to[k]) > 0.01:
				_from[k] = now[k]
				_goal[k] = _to[k]
				_gone[k] = 0
			if _gone[k] < TURNS:                         # so a goal that keeps moving holds the head still, and it stops a fifteenth short: a slip of the original
				now[k] = _from[k] + _gone[k] * (_goal[k] - _from[k]) / TURNS
				_gone[k] += 1
		x = now.x
		y = now.y
	var kept := {}
	if x == 0 and y == 0:
		return kept
	for i in _neck.size():
		var share: float = _of["neck"][i]
		var n := _neck[i]
		var q := moves.turn[n]
		kept[n] = q
		if share == 0:
			continue
		q = q.normalized()
		if i == 0:                                       # up and down goes whole to the first, about its own y
			q *= Quaternion((q.inverse() * Vector3.UP).normalized(), x)
		q *= Quaternion(Vector3.FORWARD if _of["about_z"] else Vector3.RIGHT, y * share)
		moves.turn[n] = q.normalized()
	return kept


# ---- the eyes

## 0 still, 1 wander, 2 dart about, 3 ahead of the head, 4 = back from 3 to what was before.
func eyes(mode: int) -> void:
	if mode == 4:
		if _eye_mode == 3:
			_eye_mode = _eye_before
	elif _eye_mode != 3:
		_eye_mode = mode
		if mode != 3:
			_eye_before = mode
	else:
		_eye_before = mode


## Slides the eyes to percent of their range, so many percent a round (0 = at once), and leaves them there.
func eyes_to(percent: Vector2, speed: float) -> void:
	_move_eyes(percent, speed)
	eyes(0)


## Which quarter of the picture the eyes are.
func eyes_kind(quarter: int) -> void:
	_quarter = quarter & 3
	_eyes_moved = true


## Sets goal and speed; the slower axis is slowed so that both arrive together. Below 0 nothing changes. Full range: 0.06 sideways, 0.03 up and down, as parts of the picture.
func _move_eyes(percent: Vector2, speed: float) -> void:
	if speed < 0:
		return
	_eye_goal = Vector2(0.06 * percent.x, 0.03 * percent.y)
	var way := _eye_goal - _eye
	if way == Vector2.ZERO:
		return
	if speed == 0:
		_eye = _eye_goal
		_eyes_moved = true
		return
	_eye_speed = Vector2(signf(way.x) * 0.06 * speed, signf(way.y) * 0.03 * speed)
	var far := way.abs()
	if far.y < far.x:
		_eye_speed.y *= far.y / far.x
	elif far.x < far.y:
		_eye_speed.x *= far.x / far.y


## One round of the eyes by their mode.
func _step_eyes() -> void:
	match _eye_mode:
		1:
			if _eye_speed == Vector2.ZERO and randi() % 50 == 0:
				_move_eyes(Vector2(randi_range(-30, 29), randi_range(-30, 29)) if _eye == Vector2.ZERO else Vector2.ZERO, 10)
		2:
			if _eye_speed == Vector2.ZERO:
				_move_eyes(Vector2(randi_range(50, 99) * (1 if randi() % 2 else -1), randi_range(50, 99) * (1 if randi() % 2 else -1)), 10)
		3:
			var rest := _wish - _to                      # what the neck can not do
			_move_eyes(Vector2(100 * clampf(rest.y / deg_to_rad(30), -1, 1), -100 * clampf(rest.x / deg_to_rad(15), -1, 1)), 25)
	if _eye_speed != Vector2.ZERO:
		for k in 2:
			if _eye_speed[k]:
				_eye[k] = move_toward(_eye[k], _eye_goal[k], absf(_eye_speed[k]))
				if _eye[k] == _eye_goal[k]:
					_eye_speed[k] = 0
		_eyes_moved = true


# ---- the face

## This expression from the next round on.
func express(which: int) -> void:
	_next = which


## From where one can talk to somebody, out of the words of command 31: [how near, lowest and highest difference in height, x and z of the spot in his own axes], [] = not
## in this order (bit 200 hex of Cmd31_FigureValues). Everything before it in the order is counted over.
static func talk_from(bits: int, w: PackedInt64Array) -> Array:
	if not bits & 0x200:
		return []
	var k := (int(w[0]) & 7) + 1 if bits & 1 and w else 0
	for i in range(1, 9):
		k += bits >> i & 1
	if k + 2 >= w.size():
		return []
	var half := func(x: int) -> int: return (x & 0xffff) - ((x & 0x8000) << 1)
	return [half.call(int(w[k]) >> 16), half.call(int(w[k + 1])), half.call(int(w[k + 1]) >> 16), half.call(int(w[k + 2])), half.call(int(w[k + 2]) >> 16)]


## Command 31: shares of the neck bones, how far up, down and sideways, the shortest pause between two blinks. The words lie in the order of the bits.
func values(bits: int, w: PackedInt64Array) -> void:
	_of = _of.duplicate()
	var k := 0
	if bits & 1 and w:
		var n := int(w[0]) & 7
		k = n + 1
		var share := []
		for i in _neck.size():
			share.append(PortScripts.real(int(w[i + 1])) if i < n and i + 1 < w.size() else 0.0)
		_of["neck"] = share
	for i in 7:
		var b := 2 << i
		if not bits & b or k >= w.size():
			continue
		match b:
			2: _of["up"] = PortScripts.real(int(w[k]))
			4: _of["down"] = PortScripts.real(int(w[k]))
			8: _of["side"] = PortScripts.real(int(w[k]))
			0x80: _of["pause"] = int(w[k]) & 0xffff
		k += 1


## 0 opens the lids, 1 to 3 keep them closed, 4 no blinking by chance, 5 blinking again, 6 blink now, 7 as usual.
func lids(how: int, speed := 0.0) -> void:
	match how:
		0:
			_shut = false
		1, 2, 3:
			_choose_lids(how + 3)
			_blink = 0
			_shut = true
		4, 5:
			if _no_blink != (how == 4):
				_no_blink = how == 4
				_roll()
		6:
			if not _shut:
				_blink = 0
		7:
			_shut = false
			_choose_lids(LIDS)
			if _no_blink:
				_no_blink = false
				_roll()
	_lid_speed = speed if speed > 0 else 20.0


## Another shape for closing the eyes; the one before opens.
func _choose_lids(which: int) -> void:
	if which != _lids and _shapes.has(_lids):
		_shapes[_lids].back(20)
	_lids = which


## Rolls the pause until the next blink.
func _roll() -> void:
	_blink = _of["pause"] + randi() % (int(_of["more"]) + 1)


## Command 34: expression (byte 0), lids (byte 1) and mouth (byte 2) of the first word; the second one holds the two times of the mouth and twice the speed of the lids. 255 leaves as it is. Cmd34_Face.
func order(w: PackedInt64Array) -> void:
	if w.size() < 2:
		return
	if w[0] & 255 != 255:
		express(w[0] & 255)
	if w[0] >> 8 & 255 != 255:
		lids(w[0] >> 8 & 255, (w[1] >> 16 & 255) * 0.5)
	if w[0] >> 16 & 255 != 255:
		mouth(w[0] >> 16 & 255, w[1] & 255, w[1] >> 8 & 255)


## Face_Do, 0 to 22. least and more: how long a shape of the mouth takes; 255 leaves it.
func mouth(what: int, least := 255, more := 255) -> void:
	match what:
		0, 22:
			for k in range(1, 4):
				if _shapes.has(k):
					_shapes[k].let_go()
			if what == 22:
				_mouth = 6
				_mouth_goes = false
				_hold_mouth(false)
		1, 2, 3:
			if _shapes.has(what):
				_shapes[what].start(100, 20, LONG)
		11:
			_mouth = 6
			_mouth_goes = false
		12, 13:
			_hold_mouth(what == 13)
		14:
			_mouth_open = true
		_:
			if what < 22:
				_mouth = MOUTHS[(what - 4) % 11]
				_mouth_goes = _mouth_goes or what < 11
	if least != 255:
		_mouth_least = least
	if more != 255:
		_mouth_more = more


## Keeps the mouth still, or lets it go.
func _hold_mouth(held: bool) -> void:
	if held != _mouth_held:
		_mouth_held = held
		_mouth_time = 0
		_mouth_open = false


## Expression n of this figure: [bits, how far the lids close, [shape, percent] each]; the first one when it has no such expression.
func _entry(n: int) -> Array:
	var all: Array = _of["face"]
	return all[n if n < all.size() else 0]


## One round of the face: change of expression, lids, mouth, then every shape.
func _step_face() -> void:
	if _next >= 0:
		for s: Array in _entry(_expression)[2]:
			_shape_to(int(s[0]), 0, 0)
		for s: Array in _entry(_next)[2]:
			_shape_to(int(s[0]), s[1], s[1])
		_expression = _next
		_lid_goal = _entry(_next)[1]
		_next = -1
	_step_lids()
	_step_mouth()
	for k: int in _shapes:
		_shapes[k].step()


## Shape k of an expression: from its rest to its goal; one that is being held only gets the new rest.
func _shape_to(k: int, rest: float, goal: float) -> void:
	if not _shapes.has(k):
		return
	var s: Shape = _shapes[k]
	if s.hold == LONG:
		s.rest = rest
		return
	s.start(goal, 20, 0, rest)


## Blinks when the pause is over, unless the expression forbids it (bit 4).
func _step_lids() -> void:
	if not _shapes.has(_lids):
		return
	var s: Shape = _shapes[_lids]
	if s.speed and s.now == s.goal and s.hold:            # they are shut and stay so
		if not _shut:
			s.hold = 0
		return
	if not _of["pause"] or s.speed or not int(_entry(_expression)[0]) & 0x10:
		return
	if not _no_blink:
		_blink -= 1
	if _blink <= 0:
		_roll()
		s.start(_lid_goal, _lid_speed, LONG if _shut else 0.0)


## Opens another shape of the mouth by chance, 40 to 99 percent wide, while he talks. Bit 5 of the expression has to allow it.
## One loud round is enough: the wait for the next shape then goes on through the pause, until the mouth has opened once (Face_StepMouth).
func _step_mouth() -> void:
	if _mouth_held:
		return
	var which := _shapes.keys().filter(func(k: int) -> bool: return _mouth >> k & 1)
	if not which or not int(_entry(_expression)[0]) & 0x20:      # none of the chosen shapes is in this face: the wait does not run either
		return
	if talks:
		_mouth_open = true
	if not (_mouth_open or _mouth_goes):
		return
	_mouth_time -= 1
	if _mouth_time > 0:
		return
	_mouth_time = _mouth_least + (randi() % _mouth_more if _mouth_more else 0)
	_mouth_open = false
	var s: Shape = _shapes[which.pick_random()]
	if not s.speed:
		var wide := randi_range(40, 99)
		s.start(wide, 1.6 * wide / _mouth_time, 0)


## Once a round, after the head.
func step() -> void:
	if _of["eyes"] and (not fights or PortFight.picture()):
		_step_eyes()
	if _of["face"]:
		_step_face()


## Does this face itself move change `number` of the mesh at this node? Then a movement cannot (Face_Update comes after it and writes them all).
func keeps(node: int, number: int) -> bool:
	return node == _mesh and _nodes.has(number + 1)


## Hands shapes and eyes to the figure.
func show(figure: Person) -> void:
	for k: int in _shapes:
		if _films.has(k):
			PortPictures.set_time(_films[k], _shapes[k].now)
		elif _nodes.has(k):
			figure.face(_nodes[k], _shapes[k].now * 0.01)
	if _eyes_moved and _mesh >= 0:
		_eyes_moved = false
		figure.slides(_mesh, (_eye + Vector2(64 * (_quarter & 1), 64 * (_quarter >> 1))) / 128, &"drift")
