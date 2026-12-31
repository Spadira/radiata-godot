class_name PortFlight
extends RefCounted
## The movement of those who fly (502): they walk like everybody else, and are held at a height above the ground.
## Flight_Construct, Flight_Update, Flight_HoldHeight, Flight_SetHeight; who gets it: Figure_ChooseFiles and Fight_LoadEnemies. y grows downwards.

const HEIGHT := 200.0              # until the script says another (instruction 2024, fly_height)
const CLIMB := 10.0                # the most he rises or sinks in 1/60 s
const HOLDS_IN := [1, 2, 3, 4]     # states in which the height is brought back: stands, walks, about to attack or to cast

var height := HEIGHT  # cm over the floor
var climb := CLIMB  # cm a round
var _last := Vector3.INF  # where he was a round ago
var _step := Vector3.ZERO  # how far he came in that round


## Whether somebody flies: he has only the second set of motions for fights, or both and the order of the fight asks for the second one first.
static func flies(sets: Dictionary, who: int, model: int, weapon: int, more: int, second: int) -> bool:
	if who == 1:
		return false
	var pair := model if model & 1 else model - 1
	var all: Dictionary = sets.get(str(who), {})
	var found := [false, false, false]
	for n: String in all:
		var key: Array = all[n]
		var j := int(key[0]) - more * 10
		if j >= 0 and j < 3 and int(key[1]) in [model, pair] and int(key[2]) in [weapon, 0]:
			found[j] = true
	var other: bool = found[1] or found[2]
	return other and (not found[0] or second != 0)


## Movement_SetHeight.
func set_height(to: float, by: float) -> void:
	height = to
	climb = by


## Flight_BodyStart: at his height at once.
func start(f: PortFighter) -> void:
	f.on_ground = false
	f.moves.lifts = true
	if f.ground:
		f.ground.under(f.at)
		if f.ground.word >= 0:
			f.at.y = f.ground.y - height


## Once a round, after he has moved: his height, and his step is noted.
func hold(f: PortFighter, step := 1.0) -> void:
	_hold(f, step)
	_step = f.at - _last if _last.is_finite() else Vector3.ZERO
	_last = f.at


## Thrown: the ground has him. Held still by an ailment he falls out of the air, on with the step he was making (Ailment_HoldStill). Else he hangs in the air, and while he stands, walks or goes to
## an attack he is brought to his height, by at most the climb in each round.
func _hold(f: PortFighter, step: float) -> void:
	if not f.shown or f.defeated or not f.ground:
		return
	if f.push.moves() or f.hurt in [PortFighter.FALLS, PortFighter.LIES, PortFighter.RISES]:
		return                                           # the throw has him; it ends on the ground
	if f.effects.holds():
		if not f.on_ground:
			f.push.lay(Vector3(_step.x, _step.y if _step.y < 0 else -0.001, _step.z), 0)
			f.push.begin()
			f.push.bounces = false
			if not f.push.flies():                       # cannot be thrown: the ground has him at once
				f.on_ground = true
				f._find_ground()
		return
	f.on_ground = false
	if not f.state() in HOLDS_IN:
		return
	f.ground.under(f.at)
	if f.ground.word < 0:
		return
	var to: float = f.ground.y - height
	var d := to - f.at.y
	f.at.y = to if absf(d) < climb * step else f.at.y + signf(d) * climb * step
