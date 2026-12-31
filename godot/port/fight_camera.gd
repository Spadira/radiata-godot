class_name PortFightCamera
extends RefCounted
## What turns the camera of a fight by itself: the held target, L3 and R3, and the setting Battle Camera (BattleCamera_Input, BattleCamera_TurnTo). fight.gd turns it.
## It also comes closer with each blow of a combo that meets somebody who does not guard (BattleCamera_Chain).

const TO_ENEMY := [0.0130899698, 0.139626339, 0.00261799386]      # push, limit, loss in each 60th, while R1 holds the target
const BY_BUTTON := [0.00174532924, 0.0523598790, 0.000698131684]  # the same for L3, R3 and the setting
const AFTER_HAND := -120.0         # rounds it leaves the player his own angle
const ENOUGH := 0.436332315        # nearer than that it stays, and beyond the other he runs towards it
const FACING := 2.79252672  # radians: he runs nearly straight at the camera
const PATIENCE := 120.0  # rounds he has to do so before it turns
const STICK := 20.0  # percent the stick has to move before the camera takes over again

const CLOSER := [1.0, 1.0, 1.08, 1.24, 1.56, 2.1]      # zoom behind so many blows of a combo
const AHEAD := [0.0, 0.0, 15.0, 40.0, 70.0, 120.0]     # and so many cm before him the camera looks then
const KEEPS := 0.6                 # what its target keeps of its own place in a picture of the original, two rounds: so it glides after him (command 55 of the scene script of a fight)
const BOUNDS := [-200.0, 0.0]      # and it is never higher or lower than this, wherever he is thrown
const COMES := 12.0                # rounds one step closer takes
const GOES := 24.0  # and all the way back
const STAYS := 18.0                # rounds it stays close when the combo is over

var zoom := 1.0                    # how much larger everything is seen
var ahead := 0.0                   # cm the target of the camera lies before the one who is led
var _step := 0                     # how close it is, a place in CLOSER
var _stays := 0.0                  # rounds until it goes back
var _from := [1.0, 0.0]            # zoom and cm where the way to this step began
var _way := 1.0                    # how much of that way is done, 0 to 1
var _takes := COMES                # rounds for all of it
var stays := KEEPS                 # how much its target keeps its own place now; 1 = it stands (Camera_SetTargetShare)
var _jumps := true                 # it is where he is at once: the fight begins, or somebody else had the camera
var _lets := 0.0                   # what stays loses each round
var wait := 0.0  # rounds; below 0 = the player has turned it himself
var _whose: PortFighter            # who was led when it last moved
var _sticks := [0.0, 0.0]          # how far the stick was pushed two rounds ago and in the last one


## Before the camera moves in this round.
func step(fight: PortFight) -> void:
	var me := fight.led.actor as PortFighter
	var pushed := fight.stick.length() * 90
	if fight.rails:                                      # only the zoom of a combo is left
		pass
	elif me.holds:
		fight.turning = 0
		var to := towards(me, fight.target)
		if is_finite(to):
			if absf(angle_difference(fight.angle, to)) < TO_ENEMY[0]:
				fight.turn_at_once(to)
			else:
				fight.turn_to(to, TO_ENEMY)
	elif fight.turning:
		wait = AFTER_HAND
	elif PortSettings.now.camera == 2:                   # Homing
		_home(fight, towards(me, fight.target), pushed)
	_sticks = [_sticks[1], pushed]
	_chain(me)


## One step closer for each blow of the combo of the one led by hand that met somebody unguarded; back when the combo is over for 18 rounds.
## The first blow is a step without a zoom. A new combo before it is back goes on from its own number of blows.
func _chain(me: PortFighter) -> void:
	var blows := me.made if me.by_hand and not me.alone else 0
	if _whose and _whose != me and _step:                # another one is led now: back at once (PadBrain_EndLead)
		_stays = 0.0
		_go(0, GOES)
	_whose = me
	if me.met_open:
		me.met_open = false
		if blows and blows < CLOSER.size():
			if blows < _step:
				_step = blows - 1
			_go(mini(_step + 1, CLOSER.size() - 1), COMES)
			_stays = STAYS
	elif not blows and _stays > 0:
		_stays -= 1
		if _stays <= 0:
			_go(0, GOES)
	if _way < 1:
		_way = minf(_way + 1 / _takes, 1)
		zoom = lerpf(_from[0], CLOSER[_step], _way)
		ahead = lerpf(_from[1], AHEAD[_step], smoothstep(0, 1, _way))


## Another camera of the room is taken: no zoom until the next blow (Camera_Choose).
func as_it_is() -> void:
	zoom = 1.0
	ahead = 0.0
	_way = 1.0


## Begins the way to this step.
func _go(to: int, rounds: float) -> void:
	_step = to
	_from = [zoom, ahead]
	_way = 0.0
	_takes = rounds


## The one who is led circles in a whirl: the camera does not turn with him, its target stays where it is until comes_back.
func stand() -> void:
	stays = 1.0
	_lets = 0.0


## And follows him again, more and more within so many rounds.
func comes_back(rounds: float) -> void:
	_lets = (stays - KEEPS) / rounds


## The target of this round: now = where he is, was = that of the last round. Once a round. Camera_StepTarget.
func target_of(now: Vector3, was: Vector3) -> Vector3:
	stays = maxf(stays - _lets, KEEPS)
	var to := now if _jumps else now.lerp(was, sqrt(stays))
	_jumps = false
	to.y = clampf(to.y, BOUNDS[0], BOUNDS[1])
	return to


## Somebody else has the camera from now on: no zoom.
func let_go() -> void:
	stays = KEEPS
	_lets = 0.0
	_jumps = true
	zoom = 1.0
	ahead = 0.0
	_step = 0
	_stays = 0.0
	_way = 1.0


## Turns towards the angle `to` as the setting Battle Camera asks. pushed: how far the stick is pushed. It turns faster the more is left, and rests within 25 degrees;
## when he runs towards the camera it waits two seconds first.
func _home(fight: PortFight, to: float, pushed: float) -> void:
	if not is_finite(to):
		return
	if wait < 0:
		var before: float = _sticks[1 if PortFight.recorded_rate else 0]      # compared once a picture, as for dropping an attack
		wait = 0.0 if absf(before - pushed) > STICK else wait + 1
		return
	var off := absf(angle_difference(fight.wanted(), to))
	if not fight.turns():
		if off < ENOUGH:
			wait = 0
			return
		if off >= FACING:
			wait += 1
			if wait < PATIENCE:
				return
		elif off == ENOUGH:
			return
	off = absf(angle_difference(fight.angle, to))
	var limit := 0.0261799395 if off > 2.09439516 else 0.0174532924 + 0.000124666374 * (off - 0.872664630) if off > 0.872664630 else 0.0174532924
	fight.turn_to(to, [0.000698131684 if off > 0.872664630 else 0.000349065842, limit, 0.000698131684])


## Behind him, away from his target; INF = he has none, or it is there. lead: the point the camera looks at, which lags behind and lies before him in a combo
## (BattleCamera_TowardsEnemy 20389430).
static func towards(me: PortFighter, lead: Vector3) -> float:
	if not me.target:
		return INF
	var d := me.target.at - lead
	return atan2(d.x, d.z) + PI if Vector2(d.x, d.z).length() >= 1 else INF
