class_name PortBeast
extends PortActor
## Wild creatures, guards outside, copies of people with behaviour of their own: the movement itself carries them, wherever they look; they turn at a pace of
## their own towards a goal that may move. Turner_Update, Turner_Target, Follow_Update, Actor_ApplyWay and Body_StepRoom of the game.

const ALMOST := 0.017453292        # one degree: nearer than that he has finished turning
const SHARE_OF_TURN := 0.2         # of what is left, each round, when no pace is given
const DOWN := 100.0                # so much deeper the ground may lie in one round

var free := false                  # has a set of behaviour, so he walks by himself
var behaviour := 0                 # its number
var turns_at := 0.0873             # the pace of his figure, radians a round
var stops_at := PI                 # with this much of a turn left he does not walk on
var held_by_walls := true  # false for those who fly
var slides := true  # along others and walls instead of stopping
var moved := false                 # more than 0.01 in this round
var turns := false  # is turning in this round
var wish := 0.0  # heading he wants, radians
var rises := false                 # turns as a whole, nose up or down too, and goes the way his nose points: birds that take fright
var _whole := Quaternion.IDENTITY  # his turn while he does that, and the one he wants
var _wished := Quaternion.IDENTITY
var _goal := Callable()            # where he should look, asked every round
var _goal_for := 0                 # rounds left, -1 = without an end
var _even := 0.0                   # radians a round; 0 = by a share of the rest
var _placed := Vector3.INF  # where he stood behind the last round; another place means a script has put him there


## Command 2d for the body. goal gives an angle, or NAN when there is none just now. way: 0 at once, 1 turning, 2 evenly and 3 softly in so many rounds.
func face_to(goal: Callable, way: int, rounds: int, pace: float) -> void:
	halt()
	var angle: float = goal.call()
	if is_nan(angle):
		return
	wish = wrapf(angle, -PI, PI)
	if way == 0:
		heading = wish
	elif way > 1:
		turn_to(wish, rounds, way == 3)
		return
	if pace != 0:
		_even = clampf(pace, 0, PI) if pace > 0 else turns_at
	if rounds == 0xffff or rounds > 1:
		_goal = goal
		_goal_for = -1 if rounds == 0xffff else rounds - 1


## Command 2d, kind 15, about x alone: he wants to look so far up (radians, below 0 down) and towards +z of the room, for the other two angles become 0
## (Turner_Target 0029ea00, kind 1). His way then goes up as well (Actor_ApplyWay 0028ae60).
func rise(angle: float) -> void:
	halt()
	if not rises:
		_whole = Quaternion(Basis.from_euler(Vector3(lean.x, heading, lean.z)))
	rises = true
	_wished = Quaternion(Vector3.RIGHT, angle)
	wish = 0.0


## Command 2d at somebody with bit 6, at once: the whole of him looks there, up or down too (Turner_Target 0029ea00, kind 1).
func face_whole(up: float, angle: float) -> void:
	halt()
	rises = true
	_wished = Quaternion(Basis.from_euler(Vector3(up, angle, 0)))
	_whole = _wished
	heading = wrapf(angle, -PI, PI)
	wish = heading
	lean = Vector3(up, 0, 0)


## Level again: a script puts him somewhere or lets him look at something else.
func level() -> void:
	if rises:
		rises = false
		lean = Vector3.ZERO
		wish = heading


## Nothing to look at any more; a turn that has begun still ends.
func halt() -> void:
	_goal = Callable()
	_even = 0.0
	if _swing:
		wish = heading
	_swing = []


## Whether he is still turning.
func turning() -> bool:
	return turns


## One round of turning towards the goal (Turner_Update): asks the goal anew, then goes by the fixed pace or by a fifth of what is left. Nearer than a degree counts as there.
func _aim() -> void:
	if rises:
		_whole = _whole.slerp(_wished, SHARE_OF_TURN).normalized()
		var now := Basis(_whole).get_euler()
		heading = now.y
		lean = Vector3(now.x, 0, now.z)
		turns = _whole.angle_to(_wished) >= ALMOST
		return
	if _swing:
		_swing_on()
		wish = heading
		turns = not _swing.is_empty()
		return
	if _goal.is_valid():
		if _goal_for:
			var angle: float = _goal.call()
			if not is_nan(angle):
				wish = angle
			if _goal_for > 0:
				_goal_for -= 1
		else:
			_goal = Callable()
	var d := wrapf(wish - heading, -PI, PI)
	var step_ := clampf(d, -_even, _even) if _even else d * SHARE_OF_TURN
	heading = wrapf(heading + step_, -PI, PI)
	turns = absf(d - step_) >= ALMOST


## The same bits, and those only creatures and things have: 100 slides along what is in the way (hex).
func embody(bits: int, counts: bool) -> void:
	super(bits, counts)
	held_by_walls = walls
	slides = bits & 0x100 != 0


## One round of movement. On a route, held by a script or hung on somebody he behaves like everybody else (PortActor); else the movement carries him the way he looks,
## as long as the turn that is left is less than stops_at. Those in the air also rise and sink with it.
func live() -> void:
	if not free or hung_on or part != "":
		super.live()
		turns = not _swing.is_empty()
		return
	var from := at
	if held or to >= 0 or _rest or _drift:               # a route or a script has him
		super.live()
		wish = heading
		turns = super.turning()
		moved = at.distance_to(from) > 0.01
		_placed = at
		return
	if on_ground and at != _placed:                      # put somewhere by a script
		_find_ground()
	var gone := _advance()
	_aim()
	var left_ := _whole.angle_to(_wished) if rises else absf(wrapf(wish - heading, -PI, PI))
	if rises:
		if takes_way and left_ < stops_at:
			var there := _whole * gone                   # heights grow downwards, so a nose lifted by x takes him up
			at += Vector3(there.x, 0.0 if on_ground else there.y, there.z)
	elif takes_way and left_ < stops_at:
		at += Vector3(gone.z * sin(heading) + gone.x * cos(heading), gone.y if not on_ground else 0.0, gone.z * cos(heading) - gone.x * sin(heading))
	if takes_turn and moves.turned and not rises:                      # and the turn in the movement is his too; what he still has to turn stays as it was
		_take_turn()
		wish = wrapf(wish + moves.turned, -PI, PI)


## Behind the others who were in the way come walls and ground. Walls hold everybody whose height counts from the ground; who is not held by the ground himself keeps his
## height and takes only the place from them (Body_StepRoom 002a24f0), like Darksoul 1135.
func settle(from: Vector3, bumped_: bool, free_of: Callable) -> void:
	if not free or hung_on or part != "" or to >= 0 or _rest or _drift or held:
		return
	if _from_ground and ground and at != from and (on_ground or held_by_walls):
		var goal := at
		if held_by_walls:
			var done := ground.move(from, goal, _piece)
			at = done[0] if on_ground else Vector3(done[0].x, goal.y, done[0].z)
			if not done[1] or not slides and Vector2(at.x - goal.x, at.z - goal.z).length() > 0.001:
				at = from if on_ground else Vector3(from.x, goal.y, from.z)
		else:
			ground.under(goal)
			at.y = ground.y if ground.word >= 0 else at.y
		if on_ground and at.y - from.y >= DOWN:
			at.y = from.y
		if not bumped_ and at != goal and not free_of.call(at):
			at = Vector3(from.x, at.y, from.z)
		elif ground.word >= 0:
			_piece = ground.piece
	moved = at.distance_to(from) > 0.01
	_placed = at
	_grounded = at
