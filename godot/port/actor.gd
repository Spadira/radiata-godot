class_name PortActor
extends PortJack
## Somebody who is moved by scripts: the usual movements of jack.gd, movements a script orders, a route of points, turning.
## Mover_WalkRoute, Mover_StartRoute, Mover_BeginTurn, Cmd23_Motion of the game.

## What somebody can wish for besides standing and walking: the kick, being kicked, listening, and going into the air or down from it (PortGait).
enum {KICKS = 4, KICKED = 5, LISTENS = 6, AIR = 7}
const RESTS := ["bumps", "walls", "starts_areas", "can_be_kicked"]      # what a body no longer does while it hangs on something
## number a script uses -> [what is wished for, group]
const USUAL := {1: [STAND, 0], 2: [STAND, 1], 3: [WALK, 0], 4: [WALK, 1], 5: [WALK, 2], 6: [KICKS, 0], 7: [KICKED, 0], 8: [LISTENS, 0], 9: [WALK, 3], 10: [WALK, 4],
		11: [STAND, 5], 12: [WALK, 5], 13: [KICKS, 5], 14: [KICKED, 5], 15: [LISTENS, 5], 16: [WALK, 6],
		31: [STAND, 0], 32: [WALK, 0], 33: [WALK, 1], 34: [WALK, 2], 35: [WALK, 3], 36: [STAND, 1]}      # table 34fe50; from 30 on 34fe78, of the sets for fights

const LEAP := 1.5                  # metres nobody makes in one round

var id := 0  # person, thing or creature
var figure: Person  # null = none is shown
var own: PortOwn                   # the movement that belongs to the figure itself; null = none
var parts: PortParts               # what is only there for a while; null = nothing
var face: PortFace                 # head, eyes, mouth; null = has none that moves
var shown := false  # false: he is there, but not seen
var clear := 1.0                   # how solid scripts have made him, all but single parts
var talk_from := []                # set by command 31: how near one must be to talk to him, lowest and highest difference in height, the spot beside him (x, z); [] = as in his file
var seen := 1.0                    # how solid he still is for the camera: nothing while it stands in him (CameraFade_Update)
var staged := 1.0                  # how solid he still is for the list of who is on stage: 0 = off it (SceneCast_Apply)
var stage_fades := false           # he comes on stage or leaves it little by little
var cut_waits := false             # the camera has jumped and nobody has asked since whether it stands in him
var goes_late := false             # the list asks for him no more, but he must not be talked to: he stays until that is over
var _seen_was := 1.0               # the same when dye() drew him last
var paint: PortPaint               # colours, opacity and sizes they gave him; null = none yet
var hurry := 1.0                   # faster when late, slower when early
var order := 0                     # a movement a script ordered: it stays in it when it is over
var again := 0                     # how often that begins anew, below 0 = for ever
var _then_usual := false           # after them the usual one
var _refused := false              # an order for a movement he does not have has taken the usual one away: he stops, if nothing else comes in this round
var untold := false                # just made, and nobody has given him a movement: in the original he has none, here he stands
var waiting: Array = []            # movements ordered behind the one that runs: [number, glide, from, times, takes its way, takes its turn, what else the order says]
var with_order := {}               # what else the order of the running movement says: from (where it begins, also when it begins anew), until (where it ends, 0 = its own end), alone (without the script beside it), vars, place, part (of the script that ordered it, for that one); empty = nothing
var goes_by_motion := true         # false: whatever the order of a movement says, its way does not move him, until he is shown anew without that (bit 2 of command 22)
var takes_way := true              # the way that lies in the running movement moves him; an order says so with its bit 1 (Player_Next, Actors_AdvanceMotions)
var takes_turn := true             # the same for the turn in it: bit 2 of the order. Without it the figure does not turn at all, for the node that turns is no part of it
var _usual_takes := true           # the same for the usual movement
var _usual_turns := true           # and takes_turn of it
var route: Array = []              # [place, speed, near, usual movement, mark, way from the point before]
var flat := false                  # heights do not count for the lengths of its pieces; on the way itself the ground that holds him decides that
var no_turn := false               # he keeps looking where he looks
var own_speed := false             # the speeds of the points count, not the way of the movement
var held := false  # he stands on his route
var marks := 0                     # 8 nobody can talk to him, 16 nor kick him; for people either is both
var pull: PortPull                 # a script pushes him, or he goes with somebody
static var walker := Callable()    # number -> actor
var to := -1                       # the point it goes to, -1 = on no route
var left := 0.0                    # how far that is
var length := 0.0  # cm of the whole route
var on_ground := true  # the floor carries him: both of the next two hold, and he hangs on nobody
var _born := [0x1cf, true]         # bits of the body and whether heights count from the ground, as the file of the figure has them (embody); this is what people have
var _ground_bit := true            # held by the ground (bit 2 of his body)
var _from_ground := true           # his height counts from the ground of the room; else neither floor nor walls are asked for him, as on a ladder (mark 2, Actor_Mark)
var part := ""                     # of the room he hangs on
var copy_of: PortActor              # command d3 made him from this one; null = he stands for himself
var hung_on := 0                   # the person he, or it, hangs on
var hung_at := ""                  # which part of them
var over := Transform3D.IDENTITY   # where that is now
var lean := Vector3.ZERO           # things can lie on their side
var climbs := false                # on this route he tilts up and down with the way to the next point: birds (command 28, bit 10 hex)
var _climb := 0.0                  # how far his nose is up, in radians, as he stands now
var _climb_to := 0.0               # and how far it should be; he makes up a fifth of the rest in each round (Actor_TurnTo)
const UPRIGHT_IN := 6              # rounds until who leaned stands upright when the stick moves him
var _tilt := Vector3.ZERO          # how he is turned round x and z as he stands now, radians: on a slanting ladder, lying in a scene
var _tilt_to := Vector3.ZERO       # and how he should be
var _tilt_left := -1.0             # rounds until he is; below 0 = he makes up a fifth of the rest in each
var _tilt_soft := Vector2.ZERO     # x: 1 = begins and ends softly, y: rounds in all
var leans := false                 # an animal, a cart, something large: it tilts with ground of form 2 (Turner_Slope)
var _up := Vector3.UP * -1         # the way its back points now; y grows downwards
var _stood := true                 # was held by the ground before it hung
var bumps := true                  # against people
var can_be_kicked := true          # else a kick passes through him: bit 40 (hex) of his body
var _put_away := {}                # RESTS as they were before he hung on something
var starts_areas := true           # the scripts of the floor he stands on (bit 8 of his body, PortAreas)
var stuck := 0                     # rounds in which he did not get on; from HELPED on he goes through everybody (Person_Unstick)
var walls := true                  # held by closed ground and walls (bit 2 of his body, body_bits): so a figure begins, and most plans of the day switch it off
var _least := 0.0                  # what was left to his point when it was noted last, 0 = not noted
var _grounded := Vector3.INF  # where the floor was last looked for
var _rest: Array = []              # after the last point: [from, to, rounds, of]
var _swing: Array = []             # a turn: [from, to, rounds, of, soft]
var _bend: Array = []              # the same for the way he goes on a route, and how fast he was when it began (Mover_BeginTurn)
var _course := NAN                 # where he goes on a route; his body turns there by a fifth of the rest in each round. NAN = he is on none
var _off := 0.0                    # radians his body has still to turn to that
var _too_far := false              # he keeps looking at something and has still too far to turn: no way in the next round
var stops_from := INF              # radians: with so much left to turn he does not walk on, his feet go on the spot (value +10 of his figure, export_turning.py)
var _look := Callable()            # where he should look, asked every round (Turner_Target); NAN = as before
var _look_for := 0                 # rounds left, -1 = without an end
var turns_at := 0.0873             # figure speed for negative script speeds
var _look_pace := 0.0
var _fixed_pace := false           # explicit zero is different from proportional turning
var _pace_time := 0.0
var _pace_duration := 0.0
var _pace_start := 0.0
var _pace_target := 0.0
var _look_share := 0.2  # of the rest, each round
var _look_wish := 0.0  # the direction he last wanted
var leans_to := Callable()         # and how far up or down, asked with it; not valid = he stays upright
var way := Vector3.ZERO            # what he wanted to go in this round, before anybody was in the way
var stride := 0.0                  # with it his movement runs as fast as he gets on: so far he goes in one round of it (ActorStride_Update)
var _stride_speed := 1.0  # how fast that lets the movement run
var ties := {}                     # which of four -> [his part, whom it follows, their part, beside it, turned with it] (ActorTies_Update)
var arc: PortArc                   # a script has thrown him; null = no
var _drift: Array = []             # moved by a script, whatever his feet do: [from, to, rounds, of]
var motion_speed := 1.0  # rounds of the running movement in one round: every order brings its own, the usual one keeps that of the movement before unless it is told (+d4 of the player)
var _at_once := false              # the usual movement begins without a way over, and anew if it runs already (bit 0 of an order)
var _glide_once := INF             # rounds the next change of the usual movement glides in, whatever the table says; below 0 = without way meanwhile; INF = by the table
var _hasty := 0                    # so many looks at the usual movement do not wait for the end of a half step
var _stood_in := 0                 # group he stood in last: he comes back to it after his last step
var _was: Array[Transform3D] = []  # his parts in the round before
var _is: Array[Transform3D] = []  # and now
var wind: PortWindTube            # that he blows on hair; null = none
var sparks: PortMarkSparks        # particles of his body: flames, breath; null = he has none, or nothing is drawn


## The movement he makes when nothing is ordered: standing, walking, running. not at_once: the ordered ones are played to their end before (MotionWish_Take).
## takes: whether the way in it moves him.
func usual(number: int, speed := 0.0, begin := true, at_once := true, takes := true, turning := true) -> void:
	var u: Array = USUAL.get(number, [STAND, 0])
	_mode = u[0]
	_group = u[1]
	untold = false
	_refused = false
	if speed > 0:
		motion_speed = speed
	_usual_takes = takes
	_usual_turns = turning
	_then_usual = not at_once and (order != 0 or not waiting.is_empty()) and (not waiting.is_empty() or again != 0 or not moves.ended)
	if _then_usual:
		return
	if order:
		_at_once = true                                  # out of an ordered one there is no way over by its number, only at once (MotionPlayer_WhenEnded)
		if is_inf(_glide_once):                          # he had no usual one until now (MotionWish_Note)
			_glide_once = 10.0
	order = 0
	with_order = {}
	takes_way = takes
	takes_turn = turning
	waiting.clear()
	moves.halted = false
	if begin and moves.now == 0:
		moves.begin(_number())


## The game takes him through a door: he looks to it and goes on as he went, or walks off if he stood (Doors_Update 003872f0). way: where the door is.
func walk_on(way: float) -> void:
	heading = way
	wish_heading = way
	var walks := _mode == WALK and moves.now % GROUP in [LEFT, LEFT + 1]
	usual([3, 4, 5][_group] if walks and _group < 3 else 3, _pace if walks else own_pace)


## The same without any way over: it begins in the next round, also if it runs already. glide: rounds it glides in, 0 = none, below 0 = without way meanwhile.
func usual_now(number: int, glide := 0.0, speed := 0.0, takes := true, turning := true) -> void:
	usual(number, speed, true, true, takes, turning)
	_at_once = true
	_glide_once = glide


## The usual movement he should be in; standing, if he does not have it.
func _number() -> int:
	var n: int = _group * GROUP + PortGait.TABLE[0][_mode - 1][0]
	return n if moves.has(n) else STAND


## Nothing moves him any more. Creatures and fighters have a meaning of their own for it: their turn or their walk ends.
func halt() -> void:
	stop_moving()


## Command 25: his movement stands still until he is given another one or sets out (MotionPlayer_StopAll). The same for everybody, also for creatures, copies and fighters (Cmd25_MotionStop 002d37a0).
func stop_moving() -> void:
	waiting.clear()
	order = 0
	motion_speed = 1.0
	moves.halted = true


## A movement of a set, by order. glide: 1/60 s it takes to get there, below 0 = without way meanwhile; times: how often it begins anew; takes: whether the way in it moves him.
## turning: whether the turn in it becomes his own; more: as in with_order.
func play(number: int, glide: float, from: float, times: int, at_once := true, takes := true, turning := true, more := {}) -> void:
	if not moves.has(number):
		return
	_then_usual = false
	if at_once:
		waiting.clear()
	elif order and not (moves.ended and not again) or not order and moves.now and not moves.halted and not untold:      # behind the one that runs, or behind this round of standing or walking (Player_Queue, Player_Advance)
		if waiting.size() < 8:
			waiting.append([number, glide, from, times, takes, turning, more])
		return
	untold = false
	_refused = false
	order = number
	again = times
	takes_way = takes
	takes_turn = turning
	moves.begin(number, absf(glide), from, glide < 0)
	_goes_with(more)


## An order for a movement his set does not have: nothing begins and what is ordered goes on, but the usual one is taken away all the same (Motion_Order 002bb490).
func refuse() -> void:
	_then_usual = false
	_refused = true


## Keeps what else an order says about the movement that has just begun. anew: it is a new order, so its own speed counts; a repeat keeps the one a script may have set meanwhile.
func _goes_with(more: Dictionary, anew := true) -> void:
	with_order = more
	if anew:
		motion_speed = more.get("speed", 1.0)
	if more.get("until", 0.0):
		moves.end_at = more.until


## Gives him a route; it begins with set_out. bits: 4 he does not turn, 8 the points say how fast, 10 hex he tilts with the way (Cmd28_Route).
func go(points: Array, without_height: bool, bits := 0) -> void:
	route = points
	no_turn = bits & 4 != 0
	own_speed = bits & 8 != 0
	climbs = bits & 16 != 0
	flat = without_height
	_drift = []                                          # whatever moved him before is over; whom he follows he goes on following (Mover_Clear)
	arc = null
	if pull:
		pull.pushed = false
	unstick_end()
	length = 0
	to = -1
	held = false
	_rest = []
	for i in range(1, route.size()):
		var d: Vector3 = route[i][0] - route[i - 1][0]
		if flat:
			d.y = 0
		route[i][5] = floorf(d.length())
		length += route[i][5]


## percent below 1: from the start. put: he stands on the point at once; else he goes from where he is to the point where that share is reached. past: points with this mark
## are no place to begin (0 = all are), and he always goes on to the one behind. Movement and pace are those of the point he starts from; the one he goes to may name none (Mover_StartRoute).
func set_out(percent: float, put: bool, past := 0) -> void:
	if not route:
		return
	held = false
	var faces := _wants_to_face()
	_swing = []
	_course = NAN
	_bend = []
	var last := route.size() - 1
	var start := 0                                       # the point he starts from
	if percent < 1:
		to = 0
		left = 0
		if put:
			_stand_at(0, mini(1, last))
			to = mini(1, last)
	else:
		var sum := 0.0
		var before := 0.0
		to = -1
		for i in last:
			sum += route[i][5]
			var here := 100 * sum / maxf(length, 1)
			if here >= percent and (past == 0 or route[i][4] != past):
				to = i
				var from := i
				if past == 0 and (not put or (percent - before) / maxf(here - before, 0.001) < 0.25) and i > 0:
					from = i - 1
				else:
					to = i + 1
				if put:
					_stand_at(from, to)
				left = route[from + 1][5]
				start = from
				break
			before = here
		if to < 0:                                         # past the end: he stands at the last point
			_stand_at(last - 1, last)
			at = route[last][0]
			_mode = STAND
			moves.now = 0
			usual(1)
			return
	var p: Array = route[start]
	if p[3]:                                             # what ran is stopped first, so there is no first step: he walks at once, gliding if anything ran (Mover_StartRoute)
		var ran := moves.now != 0 and not moves.halted
		if put or moves.time < 0:
			moves.now = 0                                # a glide would hold the wish up
		moves.time = 0.0                                 # stopped, the clock too: he picks up his speed while he glides in (Player_Stop)
		usual_now(p[3], 10.0 if ran and start == 0 and percent < 1 else 0.0, p[1])
	if not no_turn:
		_course = heading if put else faces
	_begin_turn()


## Command 29 and whoever is spoken to: 0 his way goes on, 1 it waits, 2 it ends. Whoever stops makes his last step and stands (Mover_Hold).
## Nothing at all happens to who has no movement under way. The end takes everything a script moves him by: route, the rest of it, a way to a place, throw and push; following somebody goes on.
func hold(how: int) -> void:
	if not on_way():
		held = false
		return
	if how and to >= 0 and route[to][3]:
		usual(11 if _group == 5 else 1, 1.0, true, false, false)
		_mode = STAND
	match how:
		0:
			held = false
			if to >= 0:
				_begin_turn()
		1:
			held = on_way()                              # who is not being moved cannot be held: what he is ordered to do meanwhile carries him
		2:
			held = false
			to = -1
			_rest = []
			_leave_course()
			_drift = []
			arc = null                                   # a throw and a push end with it; going with somebody goes on (Mover_Hold)
			if pull:
				pull.pushed = false


## Puts him on a point, looking towards another.
func _stand_at(i: int, towards: int) -> void:
	at = route[maxi(i, 0)][0]
	var d: Vector3 = route[towards][0] - at
	if d.x or d.z:
		heading = atan2(d.x, d.z)
	_find_ground()


## What the file of his figure says of his body: bits 1 bumps into others, 2 the ground holds him, 4 walls hold him, 40 (hex) can be kicked; counts: his height counts from the ground
## (Actor_SetUpParts). Things of the story have none of them: a script puts them somewhere in the air and there they stay.
func embody(bits: int, counts: bool) -> void:
	_born = [bits, counts]
	bumps = bits & 1 != 0
	can_be_kicked = bits & 0x40 != 0
	walls = bits & 4 != 0
	ground_bits(bits >> 1 & 1, counts)


## Command body_bits: is he held by the ground (1 or 0, -1 = as before), and does his height count from it? Every such command says the second anew (Cmd2f_BodyBits, Body_StepRoom).
func ground_bits(held_by_it: int, counts: bool) -> void:
	if held_by_it >= 0:
		_ground_bit = held_by_it == 1
	_from_ground = counts
	on_ground = _ground_bit and _from_ground


## The height of the floor under him, if it carries him.
func _find_ground() -> void:
	if on_ground and ground:
		ground.under(at)
		if ground.word >= 0:
			at.y = ground.y
			_piece = ground.piece
	_grounded = at


## The ground after a step of his own: where it lies more than DEEP lower he keeps his height and falls from now on, 7 up and 5 ahead like Jack, but in the
## movement he has, for hardly anybody has one for it (Throw_Update). Who is put somewhere (_find_ground) finds the ground at any depth.
func _step_down() -> void:
	if not on_ground or not ground:
		_find_ground()
		return
	ground.under(at)
	if ground.word < 0 or ground.y - at.y <= DEEP:
		_find_ground()
		return
	if not fall:
		fall = PortThrow.new()
	fall.prepare(JUMP.length(), atan2(-JUMP.y, JUMP.z), heading)
	fall.begin()
	fall.bounces = false
	below = ground.y - at.y
	falling = true
	_grounded = at


## One round of that fall. The flight alone carries him; his route waits until he is down.
func _fall_on() -> void:
	at += fall.step(below)
	ground.under(at)
	if ground.word >= 0:
		at.y = minf(at.y, ground.y)
		_piece = ground.piece
	below = ground.y - at.y if ground.word >= 0 else INF
	falling = fall.flies()
	_grounded = at


## How much of the route is behind him, 0 to 100.
func percent() -> float:
	if to < 0:
		return 100.0
	if to == 0:
		return 0.0
	var sum := 0.0
	for i in to + 1:
		sum += route[i][5]
	return clampf(100 * (sum - left) / maxf(length, 1), 0, 100)


## The place on the route at this share of the way; for comparisons.
func place_at(share: float) -> Vector3:
	var way := clampf(share, 0, 100) / 100 * length
	for i in range(1, route.size()):
		if way <= route[i][5]:
			return route[i - 1][0].lerp(route[i][0], way / maxf(route[i][5], 1))
		way -= route[i][5]
	return route[-1][0] if route else at


## Turns to this angle in so many rounds; 0 at once, below 0 by a fifth of the rest each round. soft: begins and ends slowly (Turner_SetCurve with the curved kind), in the same time.
func turn_to(angle: float, rounds: float, soft := false) -> void:
	_look = Callable()
	tilt_to(Vector3.ZERO, rounds)
	if rounds < 0:                                       # by a fifth of what is left, every round
		_swing = [heading, heading + wrapf(angle - heading, -PI, PI), 0.0, 0.0, false]
	elif rounds < 1:
		heading = wrapf(angle, -PI, PI)
		_swing = []
	else:
		_swing = [heading, heading + wrapf(angle - heading, -PI, PI), 0.0, rounds, soft]


## The other two angles of a turn, round x and z in radians; rounds as in turn_to. Every new turn has them, so who turns or walks away stands upright again (the wish
## of the turner is a whole turn, Turner_SetWish). Call it behind turn_to or keep_looking.
func tilt_to(angles: Vector3, rounds: float, soft := false) -> void:
	_tilt_to = angles
	_tilt_left = rounds
	_tilt_soft = Vector2(float(soft), rounds)
	if rounds >= 0 and rounds < 1:
		_tilt = angles


## The stick turns the whole of him, so who leans comes upright with it: from 14 degrees within 12 rounds in the original (recorded), here evenly.
func _turn() -> void:
	super()
	if _mode == WALK and _tilt_to != Vector3.ZERO:
		tilt_to(Vector3.ZERO, UPRIGHT_IN)


## One round of that. Each angle goes the shorter way for itself; the game turns all three together, which is the same at small angles.
func _tilt_on() -> void:
	if _tilt == _tilt_to:
		return
	var share := 0.2 if _tilt_left < 0 else 1 / maxf(_tilt_left, 1)
	if _tilt_soft.x and _tilt_left > 1:                  # what is left of the way after this round, against what was left before
		share = 1 - (1 - eased(1 - (_tilt_left - 1) / _tilt_soft.y)) / (1 - eased(1 - _tilt_left / _tilt_soft.y))
	_tilt = Vector3(lerp_angle(_tilt.x, _tilt_to.x, share), 0, lerp_angle(_tilt.z, _tilt_to.z, share))
	if _tilt_left >= 1:
		_tilt_left -= 1
	if share == 1 or absf(angle_difference(_tilt.x, _tilt_to.x)) + absf(angle_difference(_tilt.z, _tilt_to.z)) < 0.0001:
		_tilt = _tilt_to


## How much of a turn is done after this share of its time when it begins and ends softly: a curve of two keys whose slopes are 0 (CurveTurnCurve_Value 0021cd90).
static func eased(share: float) -> float:
	return share * share * (3 - 2 * share)


## Turner_SetSpeed. A missing speed uses a share of the remaining angle.
func _set_pace(pace: float, duration: float) -> void:
	_fixed_pace = duration >= 0 or pace != 0
	_pace_target = turns_at if pace < 0 else minf(PI, pace)
	_pace_start = _look_pace
	_pace_time = 0.0
	_pace_duration = duration
	if _fixed_pace and duration <= 0:
		_look_pace = _pace_target


func _turn_step(delta_angle: float, share: float, rounds := 1) -> float:
	if not _fixed_pace:
		return delta_angle * share
	# Turner_Update samples at the current time before advancing the curve.
	if _pace_duration > 0:
		_look_pace = lerpf(_pace_start, _pace_target, minf(1.0, _pace_time / _pace_duration))
		_pace_time += rounds
		if _pace_time > _pace_duration:
			_pace_duration = 0
	return clampf(delta_angle, -_look_pace, _look_pace)


## Follow the goal for the specified rounds, or indefinitely for -1.
func keep_looking(goal: Callable, rounds: int, pace: float, at_once: bool, duration := -1.0) -> void:
	_swing = []
	_look = goal
	_look_for = rounds
	_set_pace(pace, duration)
	_look_share = 1.0 if at_once else 0.2
	_look_wish = heading
	leans_to = Callable()
	tilt_to(Vector3.ZERO, 0 if at_once else -1)
	if at_once:
		look_on(0)


## He stops turning.
func look_away() -> void:
	_swing = []
	_look = Callable()


## The turning of this round, when his way is known (Turner_Update comes behind Mover_Update).
func look_on(rounds := 1) -> void:
	if not _look.is_valid():
		return
	if _look_for:
		var angle: float = _look.call()
		if not is_nan(angle):
			_look_wish = angle
			if leans_to.is_valid():
				tilt_to(Vector3(leans_to.call(), 0, 0), 0 if _look_share == 1 else -1)
		if _look_for > 0:
			_look_for -= rounds
	var d := wrapf(_look_wish - heading, -PI, PI)
	var by := d if _look_share == 1 else _turn_step(d, _look_share, rounds)
	heading = wrapf(heading + by, -PI, PI)
	_too_far = absf(d - by) >= stops_from
	if not _look_for and absf(d) < 0.001:
		_look = Callable()


## The way he looks who looks along his own way; less than a third of a cm in one round counts for nothing.
func along_his_way() -> float:
	return atan2(way.x, way.z) if Vector2(way.x, way.z).length_squared() >= 0.1 else NAN


const HELPED := 30
const HELP_ENDS := HELPED + 29

## Walls and closed ground hold him, as they hold Jack: the step of this round is taken again with them. free_of tells whether he would touch nobody there.
## (Body_StepRoom, second half.) Those who are led by a script through a door have the bit off.
func hold_by_walls(from: Vector3, free_of: Callable) -> void:
	if in_air() or not walls or not _from_ground or not ground or at.x == from.x and at.z == from.z:
		return
	if not on_ground:                                    # whom the ground does not hold it does not lift, but walls hold him too (Body_StepRoom)
		ground.under(from)
		_piece = ground.piece if ground.word >= 0 else -1
	if _piece < 0:
		return
	var done := ground.move(from, at, _piece)
	var there: Vector3 = done[0]
	if there.x != at.x or there.z != at.z:
		if (there.x != from.x or there.z != from.z) and not free_of.call(there):
			there = from
		at = Vector3(there.x, at.y, there.z)
		_find_ground()


## Who has not come 1 cm nearer to his point for 30 rounds (7 when he goes somewhere without a point) goes through everybody and everything for the next 29.
## Afterwards he bumps into others again as before, but walls no longer hold him (Person_Unstick, Person_UnstickEnd). Nobody is helped who stands, is held, or
## cannot be talked to.
func unstick() -> void:
	if stuck >= HELPED:
		stuck += 1
		if stuck >= HELP_ENDS:
			unstick_end()
		return
	if marks & 24 or held or to < 0 and not _rest and not _drift:
		return
	if _least and _least - 1 <= left:
		stuck += 1
		if stuck >= (HELPED if to >= 0 else 7):
			stuck = HELPED
	else:
		if not _least or _least > left:
			_least = left
		stuck = 0


## He got on, or the help is over: the count begins anew. If he was being helped, walls no longer hold him (Person_UnstickEnd).
func unstick_end() -> void:
	if stuck >= HELPED:
		walls = false
	stuck = 0
	_least = 0


## How far he got in this round sets the pace of his movement, if a script wants that.
func note_stride(from: Vector3) -> void:
	if stride:
		_stride_speed = at.distance_to(from) / stride


## Moves him there in so many rounds, whatever his feet do. Not while a route or anything else moves him already (Mover_StartCurve).
func drift_to(place: Vector3, rounds: float) -> void:
	if not on_way():
		_drift = [at, place, 0.0, maxf(rounds, 1)]


## The player has him back.
func let_go() -> void:
	# No queued order from the previous scene should take control again.
	waiting.clear()
	with_order = {}
	again = 0
	_then_usual = false
	_refused = false
	order = 0
	hurry = 1.0
	if face:
		face.straight()
	held = false
	pull = null
	marks = 0
	moves.end_second()
	bumps = _born[0] & 1 != 0
	can_be_kicked = _born[0] & 0x40 != 0
	ground_bits(_born[0] >> 1 & 1, _born[1])
	motion_speed = 1.0
	stride = 0.0
	ties = {}
	_look = Callable()
	_drift = []
	arc = null
	_swing = []
	_bend = []
	_course = NAN
	_too_far = false
	_rest = []
	to = -1
	wish_heading = heading
	_next = 0
	_find_ground()
	if moves.now >= PortMoves.SET:
		_start(STAND, 10)


## Towards the next point of the route. fast: cm he goes in a round, 0 = he sets out.
func _begin_turn(fast := 0.0) -> void:
	if no_turn:
		_bend.clear()  # Mover_BeginTurn releases the turn curve on a no-turn route.
		return
	var d: Vector3 = route[to][0] - at
	if not d.x and not d.z:
		return
	var angle := atan2(d.x, d.z)
	var from := heading if is_nan(_course) else _course   # not from where his body looks by now, but from where it was to turn (Actor_GetTurn)
	var much := absf(wrapf(angle - from, -PI, PI))
	var rounds := 6.0
	if fast >= 0.01 and much < PI / 2:                    # 15 straight ahead to 30 at a right angle, shorter above 5 a round
		rounds = 15 + 30 * much / PI
		if fast > 5:
			rounds /= fast
	if rounds < 1:
		_course = angle
		_bend = [angle, angle, 0.0, 1.0, fast]
		return
	_course = from
	_bend = [from, from + wrapf(angle - from, -PI, PI), 0.0, rounds, fast]


## Where his body turns to, if it turns, else where it looks.
func _wants_to_face() -> float:
	if not is_nan(_course):
		return _course
	return _swing[1] if _swing else heading


## The way he goes on a route turns on, and his body behind it by a fifth of the rest (Mover_WalkRoute, then Turner_Update). true = he has still so much to turn that he
## does not get on in this round: his feet go on, he turns on the spot.
func _turn_on() -> bool:
	if is_nan(_course):
		return false
	var d := wrapf(_course - heading, -PI, PI)
	heading = wrapf(heading + d * 0.2, -PI, PI)
	_off = absf(d) * 0.8
	return _off >= stops_from


## The route is over: his body turns on to where he went last.
func _leave_course() -> void:
	_swing = [] if is_nan(_course) or _look.is_valid() else [heading, heading + wrapf(_course - heading, -PI, PI), 0.0, 0.0, false]
	_course = NAN
	_bend = []


## Command 32 (Cmd32_ActorColour).
func colour(w: PackedInt64Array, bits: int, script_part: String, time: float) -> void:
	if not paint:
		paint = PortPaint.of_moves(moves)
	paint.order(w, bits, script_part, time)
	_painted()


const GLOWS := 1                      # which of the three colours of a figure a fight changes by itself

## His whole figure becomes so bright within so many rounds: 0 = black, 1 = as usual, 2 = twice as bright (Glow_Colour).
func brighten(much: float, rounds: float) -> void:
	if not paint:
		paint = PortPaint.of_moves(moves)
	paint.set_out(PortPaint.COLOUR, GLOWS, [], Vector3.INF, Vector3.ONE * much, rounds, false, false)


## The colour that goes for all of him, also for what he holds.
func light() -> Vector3:
	return paint.value(PortPaint.COLOUR, GLOWS, -1) if paint else Vector3.ONE


## Fades away as a whole and grows black with it, whatever colours he has (Glow_Fade).
func vanish(rounds: float) -> void:
	brighten(0, rounds)
	paint.set_out(PortPaint.OPACITY, PortPaint.OURS, [], Vector3.INF, Vector3.ZERO, rounds, false, false)


## One of his three colours becomes this within so many rounds (Cmd32_ActorColour for the whole figure).
func tint(slot: int, to: Vector3, rounds: float) -> void:
	if not paint:
		paint = PortPaint.of_moves(moves)
	paint.set_out(PortPaint.COLOUR, slot, [], Vector3.INF, to, rounds, false, false)


## He becomes so solid, 0 = not to be seen to 1 = whole, within so many rounds (Cmd32_Colour for the whole figure). step_fades has to be called for each of them.
func fade_to(part: float, rounds: float) -> void:
	if not paint:
		paint = PortPaint.of_moves(moves)
	paint.set_out(PortPaint.OPACITY, PortPaint.OURS, [], Vector3.INF, Vector3.ONE * part, rounds, false, false)
	if rounds <= 0:
		_painted()


## Opacity and sizes of his colours for this round.
func _painted() -> void:
	clear = paint.clear()
	var m: PortMoves.Move = moves.moves.get(moves.now)
	if paint.sizes:
		moves.bones_keep_size()
	for n: int in paint.sizes:
		if n < moves.size.size() and not (m and m.sizes.has(n)):      # a movement that changes the size itself wins
			moves.size[n] = paint.sizes[n]


const WAY_TAKES := 6.0                 # rounds in which somebody the camera runs into is gone, or there again

## One round of making way for the camera (CameraFade_Update). inside: it stands in his body; cut: the picture has jumped, so at once.
func make_way(inside: bool, cut: bool) -> void:
	cut_waits = cut_waits or cut                         # his own mark: who is passed over in the round of the jump still changes at once later
	if paint and paint.third_runs():
		return
	seen = minf(move_toward(seen, 0.0 if inside else 1.0, 1.0 if cut_waits else 1 / WAY_TAKES), staged)
	cut_waits = false


## His colours onto the figure that is seen, if they have changed, and how much of him the camera leaves.
func dye(on: Person) -> void:
	if seen != _seen_was and not paint:
		paint = PortPaint.of_moves(moves)
	if paint and (paint.changed or seen != _seen_was):
		_seen_was = seen
		paint.changed.clear()
		on.dye(func(n: int) -> Vector4: return paint.tone(n) * Vector4(1, 1, 1, seen))
		for n: int in on.casters:                          # a shadow fades along instead of going at one half
			on.casters[n].set_meta("no_shadow", paint.value(PortPaint.WHOLE, 0, n).x < 0.5)
			on.casters[n].set_meta("pale", paint.pale(n) * seen)
		on.colours_over(_over)


## How far the blends of node n of his pictures have gone: by orders, and by the movement that belongs to the figure itself.
func _over(n: int, u := 1.0) -> Dictionary:
	var out := paint.over(n) if paint else {}
	if own:
		out.merge(own.over(n, u))
	return out


## He hangs on a part of somebody (at_what), or of the room.
func hang(on_whom: int, at_what: String, room_part := "") -> void:
	if not hung_on and part == "":
		_stood = on_ground
		_put_away = {}
		for what: String in RESTS:
			_put_away[what] = get(what)
	for what: String in RESTS:                           # his body rests while he hangs: nobody bumps into him or kicks him, no wall holds him, he starts nothing (Cmd26_Attach leaves of its bits only 20, hex, and those above 80)
		set(what, false)
	hung_on = on_whom
	hung_at = at_what
	part = room_part
	on_ground = false


## Body_SetBits updates the saved body too, but only for the requested flags.
func remember_body(mask: int) -> void:
	if _put_away.is_empty():
		return
	_stood = on_ground
	for pair: Array in [[1, "bumps"], [4, "walls"], [8, "starts_areas"], [0x40, "can_be_kicked"]]:
		if mask & int(pair[0]):
			_put_away[pair[1]] = get(pair[1])


## Actor_LetGo. stays: where it is in the room, else its place counts from the room's middle now.
func let_go_of(stays: bool) -> void:
	if not hung_on and part == "":
		return
	if hung_on and stays and _is:
		var t := _is[0]
		at = Vector3(t.origin.x, -t.origin.y, -t.origin.z) * 100
		var turned := t.basis.get_euler()
		heading = -turned.y
		lean = Vector3(turned.x, 0, turned.z)
	hung_on = 0
	hung_at = ""
	part = ""
	over = Transform3D.IDENTITY
	on_ground = _stood
	for what: String in _put_away:                       # saved body including script changes (Cmd27_Detach)
		set(what, _put_away[what])
	_put_away = {}


## Is he still turning?
func turning() -> bool:
	return not _swing.is_empty() or not is_nan(_course) and _off >= 0.0174533 or _look.is_valid() and absf(wrapf(_look_wish - heading, -PI, PI)) >= 0.0174533


## Does a movement run that has an end, or does one wait? For the wait for the end of a movement (Wait_GoesOn, kind 6, bit 1). Of the usual ones standing and listening have none
## (byte 7 of their record in table 34fdc0 is ff); steps, walking and stopping do. Standing by order counts only while it glides in: movement 1 of each group, in sets of fights of each 50.
func has_motion() -> bool:
	if waiting:
		return true
	if not moves.now or moves.halted:
		return false
	var number := moves.now % PortMoves.SET
	if order:
		if again < 0 or not again and moves.ended:
			return false
	elif moves.ended or number % GROUP == STAND or by_table and number % GROUP == PortGait.LISTEN:
		return false
	var set_name: String = moves.sets.get(moves.now / PortMoves.SET, "")
	var kind := set_name.get_slice("_", 1).to_int() if "_" in set_name else 1      # 1083_5_1: the fifth part of his sets
	if kind == 1 and number % GROUP == STAND or kind == 3 and number % 50 == STAND:
		return moves.time < 0
	return true


## Is he being moved: on a way or its last bit behind the last point, put somewhere over a time, thrown or pushed? What a script means that waits for his way
## (Wait_GoesOn, kind 6, bit 2: any movement of the mover).
func on_way() -> bool:
	return to >= 0 or not _rest.is_empty() or not _drift.is_empty() or arc != null or pull != null and pull.pushed


## Has a script given him something to do that is not over yet? All that a script can wait for and that let_go() would cut off: a movement, one laid over it, a way, a turn.
func under_orders() -> bool:
	return order != 0 or not waiting.is_empty() or moves.laid() or on_way() or turning()


## Do his colours still change?
func fading() -> bool:
	return paint != null and not paint.fades.is_empty()


## One round of that.
func step_fades() -> void:
	if paint and (paint.fades or paint.sizes):
		paint.step()
		_painted()


## A round of a straight way to a place, a glide or what is left behind the last point of a route: [from, to, rounds gone, rounds in all]. true = it is over: he is there
## to 2 cm, asked before the step of this round, or its time has been over for 120 rounds, since somebody stands there. Whom the ground holds it does not lift (Mover_Update).
func _glide_on(way: Array) -> bool:
	way[2] += 1
	var rest: Vector3 = way[1] - at
	var next: Vector3 = way[0].lerp(way[1], minf(way[2] / way[3], 1))
	if _ground_bit:
		rest.y = 0
		next.y = at.y
	at = next
	if on_ground:
		_find_ground()
	return way[2] >= way[3] and (rest.length() < 2 or way[2] >= way[3] + 120)


## One round: drifting, movement, turning, route, pull.
func live() -> void:
	if _drift and not held and _glide_on(_drift):
		_drift = []
	if held:
		moves.speed = hurry
		_advance()
		_swing_on()
		_turn_on()
		return
	if arc:                                              # a throw by a script goes before a fall for want of ground
		_thrown_on()
	elif fall and fall.flies():
		_advance()
		_fall_on()
		return
	if not arc and on_ground and (at != _grounded or ground and ground.moves()):      # a script put him somewhere, or the floor under him goes
		_find_ground()
	var gone := _advance()
	_swing_on()
	if _too_far:
		gone = Vector3.ZERO
		_too_far = false
	if _rest:
		if _glide_on(_rest):
			_rest = []
	elif to >= 0:
		_walk_route(gone)
	elif gone and takes_way and goes_by_motion and not (pull and pull.how) and not _drift and not hung_on:            # no route: the movement itself carries him the way he looks (Actor_ApplyWay)
		at += Vector3(gone.z * sin(heading) + gone.x * cos(heading), 0.0 if on_ground else gone.y, gone.z * cos(heading) - gone.x * sin(heading))
		if on_ground:
			_step_down()
	_take_turn()
	if pull:
		pull.step(self, gone, walker)
		if on_ground and at != _grounded:
			_find_ground()


## One round of a throw. The one at an angle looks for the ground when he comes down; the one to a place goes through everything (Mover_Update).
func _thrown_on() -> void:
	var by := arc.step()
	at += by
	if arc.bounces and by.y > 0 and ground:
		ground.under(at)
		if ground.word >= 0 and ground.y <= at.y:
			at.y = ground.y
			arc.bounce()
	if arc.over:
		arc = null


## One round of a turn.
func _swing_on() -> void:
	if _swing:
		if not _swing[3]:
			heading += (_swing[1] - heading) * 0.2
			if absf(_swing[1] - heading) < 0.01:
				heading = wrapf(_swing[1], -PI, PI)
				_swing = []
			return
		_swing[2] += 1
		var share := minf(_swing[2] / _swing[3], 1)
		heading = wrapf(lerpf(_swing[0], _swing[1], eased(share) if _swing[4] else share), -PI, PI)
		if _swing[2] >= _swing[3]:
			_swing = []


## One round of the movement, and what comes behind it; returns its way (x to the side, z ahead).
func _advance() -> Vector3:
	if moves.halted and to < 0:
		return moves.step()  # Player_Stop clears the primary motion only.
	moves.halted = false
	if _refused:
		_refused = false
		if not order and waiting.is_empty() and to < 0:  # neither a wish nor an order: he stays in the pose he is in (MotionPlayer_Update 002baf30). On a way he is told to walk in every round
			halt()
			return Vector3.ZERO
	if not order and waiting.is_empty():                 # an order that waits has taken the wish for a usual one away (Cmd23_Motion)
		if by_table:
			PortGait.wish(self)
		else:
			_wish(_mode, _group)
	moves.speed = hurry * motion_speed
	if stride:
		moves.speed = _stride_speed
	var gone := moves.step()
	if moves.ended:
		if order or waiting:
			# Player_Advance can cross several whole repeats before the last partial one.
			if order and again and (again > 0 or not waiting):
				var from: float = with_order.get("from", 0.0)
				var span := moves.end() - from
				if span > 0 and moves.over() >= span:
					var loops := floori(moves.over() / span)
					if again > 0:
						loops = mini(loops, again)
						again -= loops
					moves.whole_loops = loops
					moves.loop_from = from
					moves.loop_end = moves.end()
					var turn_before := moves.turned
					gone += moves._travel(moves.moves[order], from, moves.end()) * loops
					moves.turned += (moves.turned - turn_before) * (loops - 1)
					moves.time -= loops * span
					moves.note_way(gone)
			if waiting and (not order or again <= 0):        # those that are left of the running one come first
				var next: Array = waiting.pop_front()
				order = next[0]
				again = next[3]
				takes_way = next[4]
				takes_turn = next[5]
				moves.begin(order, absf(next[1]), next[2], next[1] < 0)
				_goes_with(next[6])
			elif again:
				var start: float = with_order.get("from", 0.0)
				var rest := moves.over()
				if again > 0:
					again -= 1
				moves.begin(order, 0, start + rest)
				_goes_with(with_order, false)
				moves.repeats = true
				if rest > 0 and start < moves.end():
					gone += moves._travel(moves.moves[order], start, minf(moves.time, moves.end()))
					moves.note_way(gone)
			elif _then_usual:
				_then_usual = false
				order = 0
				_at_once = true
				if is_inf(_glide_once):
					_glide_once = 10.0
				takes_way = _usual_takes
				takes_turn = _usual_turns
				moves.time = moves.end()
			else:
				moves.time = moves.end()
				motion_speed = 1.0                       # nothing left to play: it is stopped, and stays as it is (Player_Stop)
		elif moves.now % GROUP == STAND or by_table and moves.now % PortMoves.SET % GROUP == PortGait.LISTEN:
			moves.time = fmod(moves.time, maxf(moves.moves[moves.now].length, 1))
			moves.ended = false
		else:
			if by_table:
				PortGait.go_on(self, moves.over())
			else:
				_go_on(moves.over())
			gone += moves.carried()
			moves.note_way(gone)
	return gone


## The turn that lies in the running movement becomes his own (Actors_AdvanceMotions, Actor_ApplyWay: behind the way of the round).
func _take_turn() -> void:
	if not takes_turn or not moves.turned:
		return
	if _swing and _swing[3] or _look.is_valid() and _look_for:      # a curve or somebody he keeps facing says how he is turned, and the turn of the movement is lost (Turner_Target, kinds 2 and 1)
		return
	var rest: float = _swing[1] - heading if _swing else 0.0
	heading = wrapf(heading + moves.turned, -PI, PI)
	if _swing:                                           # what he still has to turn stays as it was, also when his heading goes over from PI to -PI: the wish turns along with him (kind 0)
		_swing[1] = heading + rest
	_look_wish = wrapf(_look_wish + moves.turned, -PI, PI)


## A step along the route; gone: way of the movement. Whether the height counts is asked of his body, not of the route: whom the ground holds goes level and has reached a
## point when he is over or under it; everybody else goes up and down with the way (Mover_WalkRoute).
func _walk_route(gone: Vector3) -> void:
	var p: Vector3 = route[to][0]
	var d := p - at
	if _ground_bit:
		d.y = 0
	left = d.length()
	# Mover_BeginTurn measures the motion itself, even on a point-speed route.
	var motion_length := gone.length()
	if left <= route[to][2]:
		to += 1
		unstick_end()                                    # what was left to the last point says nothing about this one
		if to >= route.size():
			to = -1
			_leave_course()
			var final_speed: float = route[-1][1] if own_speed else motion_length
			var rounds := maxf(left / maxf(final_speed, 1), 1)
			_rest = [at, p, 0.0, rounds]
			if route[-1][3]:                             # he stands in the group he is in; what is left of his step no longer moves him (Mover_StandMotion)
				_mode = STAND
				_group = 5 if _group == 5 else 0
				takes_way = false
				_usual_takes = false
			return
		left = route[to][5]
		if route[to][3]:
			usual(route[to][3], route[to][1], true, false)
		_begin_turn(motion_length)
	# Keep the approach direction for this tick but take the new point's speed.
	if own_speed:
		gone = Vector3(0, 0, route[to][1])
	var fast := gone.length()
	if route[to][3]:                                     # every round: who is told to stand on his way walks on
		var u: Array = USUAL.get(route[to][3], [_mode, _group])
		_mode = u[0]
		_group = u[1]
		if route[to][1] > 0:
			motion_speed = route[to][1]
		if order or waiting:                             # a point does not cut an order short, not even the last: he walks or stands when it is over (Mover_WalkRoute gives its wish without "at once")
			_then_usual = true
			_usual_takes = true
			_usual_turns = true
	if climbs:                                           # upwards the heights get smaller (Angles_LookAt)
		_climb_to = 0.0 if _ground_bit else atan2(at.y - p.y, Vector2(p.x - at.x, p.z - at.z).length())
	elif not no_turn:                                    # who only turns is told to stand upright with it
		_climb_to = 0.0
	var way := atan2(p.x - at.x, p.z - at.z)
	if not no_turn:                                      # his body is given this course anew in every round: nothing else turns him (Actor_TurnTo)
		_swing = []
		_look = Callable()
		if _bend:                                        # a smooth curve: it begins and ends at rest (Curve_StartLine)
			_course = wrapf(lerpf(_bend[0], _bend[1], smoothstep(0, 1, _bend[2] / _bend[3])), -PI, PI)
			way = _course
		if _turn_on():
			gone = Vector3.ZERO
		if not _bend or _bend[2] > _bend[3] or fast - _bend[4] >= 4:      # over, or he has become much faster since: from the next round on anew
			_begin_turn(motion_length)
		else:
			_bend[2] += 1
	if not _ground_bit:
		var steep := atan2(p.y - at.y, Vector2(p.x - at.x, p.z - at.z).length())
		at.y += gone.z * sin(steep) + gone.y * cos(steep)
		gone.z = gone.z * cos(steep) - gone.y * sin(steep)
	at += Vector3(gone.z * sin(way) + gone.x * cos(way), 0, gone.z * cos(way) - gone.x * sin(way))
	_step_down()
	on_stairs()


## Tilts with the ground under him, or straightens up again, by a fifth of the rest in each round; at once when he was put somewhere (Turner_Slope).
func lean_on(at_once: bool) -> void:
	var to_ := Vector3.UP * -1
	if on_ground and ground:
		ground.under(at)
		if ground.word >= 0 and ground.word >> 8 & 255 == 2:
			to_ = ground.slope()
	if to_ == _up:
		return
	_up = to_ if at_once or _up.dot(to_) > 0.99999 else _up.slerp(to_, 0.2)


var by_table := true               # his sets are of the kind for the field; fighters have rules of their own (table 34fc40, in fighter.gd)

static var blind := false          # for checks that only follow the scripts: nobody is posed


var rounds := 0                    # that he has stood there
var rests := false                 # the movements of his figure and of what he holds that run by themselves stand still too
var held_for := 0                  # rounds what he holds has moved by itself
var numb := false                  # his face and the particles of his body stand still


## Where part n of him is, in the game's numbers; `else_at` when it is not known.
func part_at(n: int, else_at: Vector3) -> Vector3:
	if n < 0 or n >= _is.size():
		return else_at
	var p := _is[n].origin
	return Vector3(p.x, -p.y, -p.z) * 100


## Gives him the particles of his figure `file`, once it is there; they go with it. Notes a skin that shows what is behind it, too.
func sparkle(data: String, file: String, mods: Mods) -> void:
	if not figure or not file:
		return
	PortWarp.add_skins(figure)
	sparks = PortMarkSparks.of_body(data, mods, file)
	if sparks:
		sparks.top_level = true                          # they stay in the room where they were born
		figure.add_child(sparks)
		PortGlow.add_figure(data, file, figure, sparks.particles)


## Works out where his parts are now. jumped: nothing is drawn between the last place and this.
func note(jumped := false) -> void:
	rounds += 1
	held_for += int(not rests)
	if blind and _is:
		return
	_tilt_on()
	if PortSkip.now and _is:                             # nobody sees him, and this is most of the work of a round
		unposed = true
		return
	_pose(jumped)


var unposed := false               # a scene is skipped, and where his parts are is not worked out yet


## For whoever asks for a part of him while a scene is skipped: it is worked out now.
func posed() -> void:
	if unposed:
		_hang()
		_pose(false)


var hangs := Callable()            # and he hangs on somebody: this looks where, valid until it is done


## The place of what he hangs on.
func _hang() -> void:
	var where := hangs
	hangs = Callable()
	if where.is_valid():
		where.call()


const FACE_SETTLES := 60           # rounds after which a face has the look it was told to have

## A skipped scene is seen again: he stands as he should, his face has finished what it began, and nothing glides from where he was.
func seen_again() -> void:
	unposed = false
	if not _is:
		return
	if face and not numb:
		for i in FACE_SETTLES:
			face.step()
	_hang()
	_pose(true)


## Where his parts are, his face, his hair and all he wears. jumped as in note.
func _pose(jumped: bool) -> void:
	unposed = false
	hangs = Callable()
	moves.pose()
	if own:
		if rests:
			own.rest(moves)
		else:
			own.step(moves, jumped)
	var kept := {}
	if face:
		kept = face.bend(moves, head_at(), heading)
		if not numb:
			face.step()
	if leans:
		lean_on(jumped or not _is)
	var turned := heading                                # how he stands: upright, or as the slope under him has it
	if _climb != _climb_to:
		_climb = _climb_to if jumped or absf(_climb_to - _climb) < 0.0001 else lerpf(_climb, _climb_to, 0.2)
	var leaning := lean + _tilt + Vector3(_climb, 0, 0)
	if leans and _up.y > -0.99999 and not hung_on:
		var lying := PortGround.lying(_up, heading)
		turned = lying.y
		leaning = Vector3(lying.x, 0, lying.z)
	if moves.hair:
		if ground and not moves.hair.floor_at.is_valid():
			moves.hair.floor_at = _floor_for_hair
		moves.hair.step(moves, at, turned, leaning, over, jumped)
	var facing := parts.turn(moves, figure) if parts else {}      # what looks at the camera
	var fresh := moves.matrices(at, turned, leaning, over)
	for n: int in facing:
		moves.turn[n] = facing[n]
	if moves.hair:
		moves.hair.give_back()
	for n: int in kept:
		moves.turn[n] = kept[n]
	for t: Array in ties.values():
		_tie(fresh, t)
	_was = fresh if jumped or _is.size() != fresh.size() or not _is or _is[0].origin.distance_squared_to(fresh[0].origin) > LEAP * LEAP else _is      # who was put elsewhere does not fly there
	_is = fresh
	if wind:
		wind.step(moves.now % PortMoves.SET, maxf(moves.time, 0), _is[0])
	if sparks and not numb:
		sparks.body_step(moves, own._time if own else float(rounds), _is, shown)


var _hair_spot := PackedInt32Array([-1, -1])      # where the last search for ground under the hair ended, so that the next begins there


var _hair_ground: PortGround       # the ground that search was on: in another room its place means nothing


## The ground under a point of hair or cloth, INF = none.
func _floor_for_hair(p: Vector3) -> float:
	if ground != _hair_ground:
		_hair_ground = ground
		_hair_spot = PackedInt32Array([-1, -1])
	return ground.below(p, _hair_spot) if ground else INF


## One part of him, with all that hangs on it, goes where a part of somebody else is.
func _tie(places: Array[Transform3D], t: Array) -> void:
	var by := walker.call(t[1]) as PortActor
	var n := moves.numbered(t[0]) if t[0] else 0
	if not by or n < 0:
		return
	by.posed()
	var m := by.moves.numbered(t[2]) if t[2] else 0
	if m < 0 or m >= by._is.size():
		return
	var to_: Transform3D = by._is[m].orthonormalized()
	var beside := Vector3(t[3].x, -t[3].y, -t[3].z) * 0.01
	var there := Transform3D(to_.basis.scaled_local(places[n].basis.get_scale()), to_ * beside if t[4] else to_.origin + beside)
	var by_so_much := there * places[n].affine_inverse()
	var hit := {n: true}
	places[n] = there
	for i in moves.line:
		if hit.has(moves.parent[i]):
			hit[i] = true
			places[i] = by_so_much * places[i]


## Where his head is, as the game counts.
func head_at() -> Vector3:
	posed()
	var n := moves.numbered("LOOK")
	if n < 0 or n >= _is.size():
		return at
	var o := _is[n].origin * 100
	return Vector3(o.x, -o.y, -o.z)


## [set, movement] if he plays one that is not his own.
func _lent_now() -> Array:
	return []


## Where a part is between two rounds. One shrunk to nothing has no turn to glide between: only its place goes on.
static func between_rounds(before: Transform3D, now: Transform3D, u: float) -> Transform3D:
	if is_zero_approx(before.basis.determinant()) or is_zero_approx(now.basis.determinant()):
		return Transform3D(now.basis, before.origin.lerp(now.origin, u))
	return before.interpolate_with(now, u)


## Between the last two rounds, u from 0 to 1.
func show_between(u: float) -> void:
	if not figure:
		return
	figure.visible = shown and not _is.is_empty()
	if not shown or not _is:
		return
	var now: Array[Transform3D] = []
	now.resize(_is.size())
	for i in _is.size():                                 # between_rounds, written out: it is asked for a thousand nodes in every picture
		var a := _was[i]
		var b := _is[i]
		if is_zero_approx(a.basis.determinant()) or is_zero_approx(b.basis.determinant()):
			now[i] = Transform3D(b.basis, a.origin.lerp(b.origin, u))
		else:
			now[i] = a.interpolate_with(b, u)
	figure.stand(now)
	if sparks:
		sparks.particles.show_between(u)
		var c := paint.tone(-1) if paint else Vector4.ONE
		sparks.particles.colour(Color(c.x, c.y, c.z, clear * seen))
	if own:
		own.show(moves, clear * seen, u)
		if own.goes_over():
			figure.colours_over(_over.bind(u))
	if parts:
		parts.show(moves, figure, clear * seen, _lent_now())
	if moves.own_laid:
		moves.own_laid.show(figure, parts, paint, clear * seen)
	if moves.strengths:
		moves.show_faces(figure, face)
	if face:
		face.show(figure)
