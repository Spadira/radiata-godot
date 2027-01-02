class_name PortJack
extends RefCounted
## Who is led: from the stick to a place in the room, one round of 1/60 second at a time.
## Jack_Update, the rules for movements of kind 1, the turner and Body_StepRoom of the game (field.md, actors.md, walking.md of radiata-decomp).

enum {STAND = 1, WALK = 2}
const GROUP := 30                  # movements in a group: 0 walks, 1 runs, 2 the pace between
const LEFT := 3                    # number of the left step in a group; LEFT + 1 the right one
const KICK := 8  # number of the movement
const JUMPS := 7                    # jumping off an edge; only Jack's figure and one other have it
const LEAVES := 5.0                # where in that movement he leaves the ground,
const FLIES := [15.0, 50.0]        # and where he is highest and lands (command of the script beside it)
const JUMP := Vector3(0, -7, 5)    # the way of the jump in a round, seen from himself (cm; y grows downwards)
const PACE := 1.2                  # what he walks at without anything worn
const PACE_MOST := 1.5             # and at most with it (Jack_Pace)
const SHARE := 0.6                 # of the rest of a turn in each round: quick turning, a wish of ours and not the original's
const TURNS_FROM := PI / 4          # further round than this is another direction (our own choice): towards it he sets out before he has come to a stand
const DEEP := 100.0                # a step down up to this is just a step

var moves: PortMoves  # his movements
var ground: PortGround  # floor of this room
var at := Vector3.ZERO  # place as the game counts: centimetres, y downwards
var heading := 0.0                 # 0 = towards +z of the game, grows towards +x
var wish_heading := 0.0  # where the stick wants him to look
var falling := false               # the ground is too far below for a step: he waits to jump, or is in the air
var fall: PortThrow                # his flight; null = never fell
var below := 0.0                   # how far the ground is below him (cm)
var door := 0                      # number of the door he stands in
var before_door := 0               # number of the door he stands in front of
var no_steps := false              # his feet leave nothing and are not heard, until a script switches them on again (command 37, kind ff)
var footsteps := 0                 # what a script orders for the sound of his steps: 1 heard, 2 silent, 0 = as his figure has it (command 31)
var bumped := false  # a wall held him in this round
var aside := Callable()            # (from, to, only asks) -> where people in the way leave room for him
var swing := Callable()            # (from, way) -> the way beside a door that swings
var _haste := 1.0                  # how fast the jump's movement runs: each part of it ends with that part of the flight
var _piece := -1  # piece of the floor he stands on
var _stairs := 0                   # up 3 or down 4: the walking he takes on them in the next round
var _next := 0                     # movement that waits for the end of the running one
var _glide := 0.0  # rounds it glides in
var _pace := 1.0  # speed of that movement
var own_pace := PACE                # how much faster than the movement was made he walks: PACE and what he wears for it
var walk_only := false
var block_walk := false
var double_pace := false
var middle_only := false           # what he wears holds him at the middle pace (effect 116)
var _came := 0.0                   # where the stick pointed when he last walked
var _mode: int = STAND                 # what the stick asked for in the last round
var _group := 0  # 0 walk, 1 run, 2 between


## Puts him into a room, standing. place as the game counts; the floor there decides his height.
func enter(floor_now: PortGround, place: Vector3, facing: float) -> void:
	ground = floor_now
	heading = facing
	wish_heading = facing
	ground.under(place)
	at = Vector3(place.x, ground.y if ground.word >= 0 else place.y, place.z)
	falling = false
	fall = null
	_note()
	moves.speed = 1.0
	moves.now = 0
	moves.begin(STAND)
	_next = 0
	_mode = STAND


## way: which direction the stick points in the room (radians) and how far it is pushed, 0 to 90.
## The order is the original's: first the movement goes on, with what was wished for in the round before; then the stick is read, he turns and makes the step.
func step(way: float, push: float, kick := false) -> void:
	if moves.now != KICK and moves.now != JUMPS:
		if _may_wish():
			_wish(_mode, _group)
	moves.speed = _haste if fall and fall.flies() else _pace
	var gone := moves.step()
	if moves.ended:
		var over := moves.over()
		if moves.now == STAND:                             # goes on without an end
			moves.time = over
			moves.ended = false
		else:
			_go_on(over)
			gone += moves.carried()
			moves.note_way(gone)
	_read(way, push, kick)
	if fall and fall.flies():
		_fly()
		return
	if falling and (moves.now != JUMPS or moves.time >= LEAVES):
		_jump()
		return
	_turn()
	_walk(gone)


## While a movement glides in no wish is looked at: 4 rounds when he sets out, 10 when he comes to a stand (MotionWish_Take 002bb240). Not the original's: towards another
## direction he sets out at once, so that a turn through the middle of the stick does not stop him.
func _may_wish() -> bool:
	return moves.time >= 0 or moves.now == STAND and _mode == WALK and absf(angle_difference(_came, wish_heading)) > TURNS_FROM + 0.001


## What the stick and the button ask for: standing, a pace, or the kick. Below 15 of 90 the stick counts as let go. During a kick nothing is asked.
func _read(way: float, push: float, kick: bool) -> void:
	_mode = STAND
	_group = 0
	_pace = 1.0
	if moves.now == KICK or moves.now == JUMPS:
		return
	if falling:                                            # noticed in the round before (Throw_Update)
		if moves.has(JUMPS) and not (fall and fall.flies()):
			_next = 0
			_start(JUMPS, 4, 0, true)
		return
	if kick and moves.has(KICK) and moves.time >= 0:       # pressed while a movement glides in it is lost: its wish has no mark for waiting (Jack_Update 00387e90, MotionWish_Take 002bb240)
		wish_heading = heading
		_next = 0
		_start(KICK, 6)
	elif push > 15:
		_mode = WALK
		wish_heading = way
		if moves.now != STAND:
			_came = way
		var middle := 82.0 if moves.has(GROUP + LEFT) else 90.0
		var slow := 50.0 if moves.has(2 * GROUP + LEFT) else middle
		if push <= slow:
			var walks := moves.now % GROUP in [LEFT, LEFT + 1] and moves.time >= 0
			_pace = push / slow if walks else 1.0              # how far the stick is pushed counts once he really walks
		else:
			_group = 2 if push <= middle else 1
		if middle_only and moves.has(2 * GROUP + LEFT):
			_group = 2
		# Jack_Update applies story restrictions after the equipment effect.
		if walk_only:
			_group = 0
		if block_walk and _group == 0:
			_mode = STAND
		else:
			_pace *= 2.0 if double_pace else own_pace


## What the wish means for the movement that runs.
func _wish(mode: int, group: int) -> void:
	if _stairs and mode == WALK and group in [0, 2]:
		group = _stairs
	_stairs = 0
	var number := moves.now % GROUP
	var mine := moves.now / GROUP
	_next = 0
	if mode == STAND:
		if number != STAND:
			_start(STAND, 10, 0, true)
	elif number == LEFT or number == LEFT + 1:
		if mine != group and (mine in [3, 4]) != (group in [3, 4]):      # on to stairs or off them: at once (MotionRules_FindRecordKind1)
			_start(group * GROUP + (LEFT + 1 if number == LEFT else LEFT), 4)
		elif mine != group:                                # another pace: with the next step
			_next = group * GROUP + (LEFT + 1 if number == LEFT else LEFT)
			_glide = 4
	else:
		_start(group * GROUP + LEFT, 4)


## Begins a movement, or standing when he has no such one. glide: rounds from the pose before into it, over: rounds that are over already.
func _start(number: int, glide: float, over := 0.0, still := false) -> void:
	if not moves.has(number):
		number = STAND
	moves.begin(number, glide, over, still)


## A movement has ended: the one that waits, the other step, or standing.
func _go_on(over: float) -> void:
	if _next:
		_start(_next, _glide, over)
		_next = 0
		return
	var number := moves.now % GROUP
	if number == LEFT:
		_start(moves.now + 1, 0, over)
	elif number == LEFT + 1:
		_start(moves.now - 1, 0, over)
	else:
		_start(STAND, 0, over)


## He leaves the ground (Throw_SetWay, Throw_Begin): forwards and up a little, whatever his feet did before, and without bouncing when he lands.
func _jump() -> void:
	if not fall:
		fall = PortThrow.new()
	fall.prepare(JUMP.length(), atan2(-JUMP.y, JUMP.z), heading)
	fall.begin(FLIES if moves.now == JUMPS else [], moves.time)
	fall.bounces = false
	_haste = fall.hurry(below)
	_fly()


## Has he touched the ground in this round to be thrown up again? Only fighters bounce.
func springs() -> bool:
	return false


## Is he in the air, falling or thrown?
func in_air() -> bool:
	return fall != null and fall.flies()


## One round in the air. The flight alone carries him, not the movement, he cannot turn, and neither walls nor people let him through.
## What the ground is below him counts from where he is now: he has landed when it is reached (Throw_Update, Mover_ApplyThrow, Body_StepRoom).
func _fly() -> void:
	var part := fall.state
	var way := fall.step(below)
	var goal := at + way
	if aside:
		goal = aside.call(at, goal, false)
	var to: Array = ground.move(at, goal, _piece)
	bumped = not to[1]
	at = Vector3(to[0].x, minf(at.y + way.y, ground.y) if ground.word >= 0 else at.y, to[0].z)
	below = ground.y - at.y if ground.word >= 0 else INF
	falling = fall.flies()
	if fall.state != part:                                 # counted once for each part (Throw_CountPictures)
		_haste = fall.hurry(below)
	_note()


## Turns him by a share of the way to where the stick points.
func _turn() -> void:
	heading = wrapf(heading + wrapf(wish_heading - heading, -PI, PI) * SHARE, -PI, PI)


## The step itself. gone: how far the movement carries him in this round, seen from himself (cm). In the order of Body_StepRoom: a door that swings, people,
## walls, the height of the ground, and then once more people: whom he would touch now he may not be pushed off again, so he stays where he is.
## Ground more than DEEP lower is not stepped down to: he keeps his height and jumps (see _jump).
func _walk(gone: Vector3) -> void:
	var facing := wish_heading                             # the way counts at once, the figure follows
	var step_ := Vector3(gone.z * sin(facing) + gone.x * cos(facing), 0, gone.z * cos(facing) - gone.x * sin(facing))
	if swing:
		step_ = swing.call(at, step_)
	var goal := at + step_
	if aside:                                              # people first, then walls, then whether he touches somebody after all (Body_StepRoom)
		goal = aside.call(at, goal, false)
	var to: Array = ground.move(at, goal, _piece)
	bumped = not to[1]
	var place: Vector3 = to[0]
	if ground.word < 0:
		return
	if aside:
		var free: Vector3 = aside.call(at, place, true)
		if free.x != place.x or free.z != place.z:
			ground.under(at)
			place = Vector3(at.x, ground.y, at.z)
	falling = place.y - at.y > (0.0 if falling else DEEP)      # y grows downwards: the ground lies deeper
	if falling:
		below = place.y - at.y
		place.y = at.y
	at = place
	_note()
	on_stairs()


## Stairs (ground of form 1) have a walking of their own, up and down, if he looks within 60 degrees of straight up or down (Person_WalkOnStairs).
## Only for walking, not for running, and only if his figure has those movements. It counts from the next round on.
func on_stairs() -> void:
	_stairs = 0
	if ground.word < 0 or ground.word >> 8 & 255 != 1 or _mode != WALK or not _group in [0, 2]:
		return
	var down := ground.downhill()
	var off := absf(wrapf(atan2(down.x, down.y) - heading, -PI, PI)) if down else PI / 2
	if off > PI / 3 and off < TAU / 3:
		return
	if off > PI / 2 and (moves.has(3 * GROUP + LEFT) or moves.has(3 * GROUP + LEFT + 1)):
		_stairs = 3
	elif moves.has(4 * GROUP + LEFT) or moves.has(4 * GROUP + LEFT + 1):
		_stairs = 4


## Reads the doors from the number of the ground: up to 100 he stands in the door, above it in front of door n - 100.
func _note() -> void:
	_piece = ground.piece
	var n := ground.word >> 16 & 255 if ground.word >= 0 else 0
	door = n if n <= 100 else 0
	before_door = n - 100 if n > 100 else 0
