class_name PortLasting
extends RefCounted
## What fighters start on themselves without a hit, a thing or a command: effects that last (nobody can aim at him, only one kind of attack works, one HP stays, a sure guard) and the lasting look of
## their figure that goes with them. It stands in the scripts of their own files: script 2 of set 20 once they are shown, script 3 from half of the HP on, and the scripts beside single movements.
## FigureEffects_Load, FigureEffects_Update and Cmdd5_Effect of the game; read as rows by tools/export_own_effects.py (battle/own_effects.json).

const HALF := 51                   # percent of his HP: below this the second look begins
const FIRST_LOOK := 1              # number of the lasting movement every figure begins with
const NEAR_WALL := 200.0            # cm: so near a wall ends a rush
const LAST_LOOK := 3               # the one the Archdemon keeps in the end

static var _all := {}              # the file, read once: starts, looks, half, moves, bumps, fades, begins, back, leaves, goes, rushes, skips, joins, comes, figures

static var _steps := {}            # feet_off.json, read once: when the feet of a fighter leave and sound like nothing
static var _glides := {}           # own_glides.json, read once: movements that move him themselves

var _fight: PortFight
var _cloak: PortCloak              # fighters that hide behind what is behind them
var _goes := {}                    # PortFighter -> [where to, cm a round, where he is, is it the way back] of such a movement
var _rounds := {}                  # PortFighter -> how often the running part of his rush was played again
var _seen := {}                    # PortFighter -> [movement, time, name of its set and number there, have its last rows been done] of the round before
var _turns := {}                   # PortFighter -> rounds until his second look goes over into the third


## Reads the list, once for all fights. 
func _init(folder: String, fight: PortFight) -> void:
	_fight = fight
	_cloak = PortCloak.new(folder)
	var path := PortKnown.tried(folder.path_join("battle/own_effects.json"))
	if not _all and FileAccess.file_exists(path):
		_all = PortKnown.json(path)
	path = PortKnown.tried(folder.path_join("battle/own_glides.json"))
	if not _glides and FileAccess.file_exists(path):
		_glides = PortKnown.json(path)
	if not _steps:
		_steps = PortKnown.json(PortKnown.tried(folder.path_join("battle/feet_off.json")))


## He is shown: what his own file starts for his variant of the record (script 2 of set 20).
func begin(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	var starts: Dictionary = _all.get("starts", {}).get(str(f.id), {})
	for variant: String in ["", str(f.variant)]:
		for e: Array in starts.get(variant, []):
			a.effects.start_own(int(e[0]), int(e[1]))
	var look: int = _all.get("looks", {}).get(str(f.id), {}).get(str(f.variant), FIRST_LOOK)
	if look != FIRST_LOOK:
		_turn(f, look)


## After a round of his: what the script beside his movement starts and ends between the time before and now, and his look at half of his HP.
func watch(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	_cloak.step(a, PortPeople.file_of(f.id))
	a.flash.step(a)
	if not a.blows:
		return
	var was: Array = _seen.get(a, [0, 0.0, ["", 0], true])
	var from: Array = a.lent.get(a.moves.now, ["%d_3_%d" % [PortPeople.file_of(f.id), f.moves], a.moves.now])      # a miracle lent to him has rows of its own
	var begun: bool = was[0] != a.moves.now or was[1] > a.moves.time and not a.moves.wound()
	if begun and not was[3]:
		_do(a, was[2], INF, INF)
		_feet(a, was[2], INF, INF)
	_do(a, from, -INF if begun else float(was[1]), a.moves.time)
	_feet(a, from, -INF if begun else float(was[1]), a.moves.time)
	var at_end: bool = a.moves.ended or not begun and was[3]
	if at_end and (begun or not was[3]):
		_do(a, from, INF, INF)
		_feet(a, from, INF, INF)
	_seen[a] = [a.moves.now, a.moves.time, from, at_end]
	if was[0] != a.moves.now:                            # a guard that begins anew by itself is not over: he stays down
		_glide(a, was[2], INF, INF)
	_glide(a, from, -INF if was[0] != a.moves.now else float(was[1]), a.moves.time)
	if _goes.has(a):
		_goes[a][2] = _goes[a][2].move_toward(_goes[a][0], _goes[a][1])
		a.at = _goes[a][2]                               # the floor does not stop him: that of the pool is higher than where he goes
		if a.at == _goes[a][0] and _goes[a][3]:
			_goes.erase(a)
	_at_his_place(f, from, -INF if begun else float(was[1]))
	var starts_at: float = _all.get("begins", {}).get(from[0], {}).get(str(int(from[1])), 0.0)
	if starts_at > 0 and a.moves.time >= 0 and a.moves.time < starts_at:      # the script sets the time ahead at once
		a.moves.go_to(starts_at)
	if begun:
		_rounds.erase(a)
		var before: Array = was[2]                       # the script of a movement outlives it by a round: who leaves at its very end is gone all the same
		var leaves := float(_all.get("leaves", {}).get(before[0], {}).get(str(int(before[1])), -1.0))
		if leaves >= 0 and leaves > was[1] and leaves <= was[1] + 2 and not a.hurt:      # below 0 = this movement takes nobody out; the time is below 0 too while he glides into one
			a.leaves()
			return
	_course(f, from, -INF if begun else float(was[1]))
	_look_at_half(f)


## The rows of one movement for the times after `after` up to `now`; INF for both = those for its end: when it is over, or left before that.
func _do(a: PortFighter, from: Array, after: float, now: float) -> void:
	for list: String in ["moves", "bumps", "fades"]:
		for r: Array in _all.get(list, {}).get(from[0], {}).get(str(int(from[1])), []):
			if not (now == INF if r[0] is String else now != INF and r[0] > after and r[0] <= maxf(now, 0)):
				continue
			if list == "bumps":
				a.lets_through = int(r[1]) == 0
			elif list == "fades":
				if r.size() > 3 and float(a.moves.now) in r[3]:      # the next movement goes on with it
					continue
				a.fade_to(float(r[2]), float(r[1]))
				if r.size() > 4:                                 # and grows dark with it, or bright again
					a.tint(int(r[4][0]), Vector3(r[4][1], r[4][2], r[4][3]), float(r[1]))
			elif r[2] == null:
				a.effects.end_own(int(r[1]))
			else:
				a.effects.start_own(int(r[1]), int(r[2]))


## His feet are switched off and on again by the script beside a movement (command 37 of kind ff): only for the arms of the Trap Octopus, off once one has been thrown down, on while it rises. after, now: as in _do.
func _feet(a: PortFighter, from: Array, after: float, now: float) -> void:
	for r: Array in _steps.get(from[0], {}).get(str(int(from[1])), []):
		if now == INF if r[0] is String else now != INF and r[0] > after and r[0] <= maxf(now, 0):
			a.no_steps = int(r[1]) == 0


## The head of the Trap Octopus sinks two metres while it guards and comes up again afterwards, in a straight line (Cmd30_Place, Mover_StartCurve). after, now: as in _do, but its end comes only when the movement is left.
func _glide(a: PortFighter, from: Array, after: float, now: float) -> void:
	for r: Array in _glides.get(from[0], {}).get(str(int(from[1])), []):
		if now == INF if r[0] is String else now != INF and r[0] > after and r[0] <= maxf(now, 0):
			var spot: Array = _fight.spot_of(int(r[2]))
			_goes[a] = [spot[0] + Vector3(r[3], r[4], r[5]).rotated(Vector3.UP, spot[1]), float(r[1]), a.at, r[0] is String]


## The arms of the octopus rise where the fight has put them, not where they fell.
func _at_his_place(f: PortFight.Fighter, from: Array, after: float) -> void:
	var a := f.actor as PortFighter
	var time: float = _all.get("back", {}).get(from[0], {}).get(str(int(from[1])), -1.0)
	if time >= 0 and time > after and time <= a.moves.time:
		var spot: Array = _fight.spot_of(f.place)
		a.at = spot[0]
		a.heading = spot[1]


## What the script of his movement does with himself in the fight, for the times after `after` up to now: he goes to a free place, leaves, runs on, or brings somebody else.
func _course(f: PortFight.Fighter, from: Array, after: float) -> void:
	var a := f.actor as PortFighter
	var here := func(list: String, none: Variant) -> Variant: return _all.get(list, {}).get(from[0], {}).get(str(int(from[1])), none)
	var due := func(t: float) -> bool: return t > after and t <= a.moves.time
	for r: Array in here.call("joins", []):
		if due.call(float(r[0])):
			_fight.joins.bring(f, r, _all["comes"].get(str(int(r[1])), [[], 0]))
	var goes: Array = here.call("goes", [])
	if goes and due.call(float(goes[0])):
		var spot := _fight.joins.free_place(int(goes[1]), a)
		if spot:
			a.at = spot[0]
			if a.target:
				a.heading = atan2(a.target.at.x - a.at.x, a.target.at.z - a.at.z)
			else:
				a.heading = spot[1]
			a.wish_heading = a.heading
		elif goes[2] != null:
			a.moves.go_to(float(goes[2]))
			return
	var leaves := float(here.call("leaves", -1.0))
	if leaves >= 0 and due.call(leaves):
		a.leaves()
	for r: Array in here.call("skips", []):
		if due.call(float(r[0])):
			a.moves.go_to(float(r[1]))
			return
	for r: Array in here.call("rushes", []):
		if due.call(float(r[0])):
			_rounds[a] = _rounds.get(a, 0) + 1
			a.moves.go_to(float(r[2] if a.has_met() or _rounds[a] >= int(r[3]) or wall_ahead(a, NEAR_WALL) else r[1]))


## Is a wall that far ahead of him, in cm along the ground? (Cond_WallBetween with a point ahead)
static func wall_ahead(a: PortFighter, far: float) -> bool:
	if not a.ground:
		return false
	a.ground.under(a.at)
	var found := a.ground.parts(a.at, a.at + Vector3(sin(a.heading), 0, cos(a.heading)) * far, a.ground.piece)
	a.ground.under(a.at)                                 # it was asked for the place ahead
	return found


## Script 3: at half of the HP one lasting movement of the figure once, then the other without end. The Archdemon's battle script asks which it is (question 16).
func _look_at_half(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	var two: Array = _all.get("half", {}).get(str(f.id), [])
	if not two:
		return
	if a.look_now == FIRST_LOOK and int(f.values.record["hp"]) * 100 / f.values.most_hp() < HALF:
		_turn(f, int(two[0]))
		_turns[a] = float(_figure(f).get(str(int(two[0])), [0.0])[0])
	elif _turns.get(a, 0.0) > 0:
		_turns[a] -= 1
		if _turns[a] <= 0:
			_turn(f, int(two[1]))


## Lays lasting movement n of his figure in the place of the one before.
func _turn(f: PortFight.Fighter, n: int) -> void:
	var a := f.actor as PortFighter
	a.look_now = n
	look_again(f)


## The look he has now, laid on his figure: also when that comes later than he does, as in a fight that begins with the zoom.
func look_again(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	var one: Array = _figure(f).get(str(a.look_now), [])
	if a.own and one:
		a.own.change(one)


## number of the lasting movement -> [length, tracks] of his figure.
func _figure(f: PortFight.Fighter) -> Dictionary:
	return _all.get("figures", {}).get(str(PortPeople.file_of(f.id)), {})
