class_name PortJoins
extends RefCounted
## Who joins a fight because the script of somebody's movement makes a fighter: those a creature calls for help, and the rider who gets off his beaten mount.
## Cmd20_Actor, Cmdd0_FighterAct and Cmdd2_FighterList of the game; the rows are `joins` and `comes` of battle/own_effects.json, lasting.gd says when.

const RIDES := "ChangeBox"         # part of a mount where its rider stands when he has got off
const RIDER := "RideBox"           # part of a mount that carries the rider's figure; it vanishes with him
const GETS_OFF := 7 * PortMoves.SET + 31      # the movement for it, from his set for stories (part 1, set 19)
const MOUNT_FADES := 30.0          # rounds until the mount is gone
const BELOW := 80.0                # cm under the part named, for those who come out of their caller (heights grow downwards)
const PLACES := {1: [150, 169], 2: [240, 249], 4: [160, 169]}      # which free place -> first and last number of the room's places
const NOBODYS := 15                # the side of those who belong to nobody
const BRAIN := 1                   # number of the battle script they get
const OF_HIS_KIND := {1063: 1, 1064: 1}        # guards who call one of their own variant when it is this one; for any other variant, and by everybody else, variant 0 is called (movements 27 of 1449_3_1, 28 of 1450_3_1)
const HIDDEN := 0.001              # size of a part nobody shall see; not 0, his hair could not be worked out below it

var _fight: PortFight
var _folder := ""                  # data
var _mods: Mods
var _seen := true                  # are figures shown
var _coming: Array[PortFighter] = []   # those who came out of their caller: until they fight nobody bumps into them
var _mounts := {}                  # beaten mount -> time of its movement at which it stays while it fades


## For one fight.
func _init(fight: PortFight, folder: String, mods: Mods, seen: bool) -> void:
	_fight = fight
	_folder = folder
	_mods = mods
	_seen = seen


## One round: beaten mounts fade and are gone; who came out of his caller and fights now can be bumped into.
func step() -> void:
	for a: PortFighter in _coming.duplicate():
		if not a.returning:
			a.lets_through = false
			_coming.erase(a)
	for a: PortFighter in _mounts.keys():
		a.moves.go_to(_mounts[a])
		a.step_fades()
		if a.clear <= 0:
			a.leaves()
			_mounts.erase(a)


## Carries out one row: [time, who, model, at most so many of the side, where]. comes: [movements before he fights, rounds he fades in]. null = there are enough of them, or no place is free.
func bring(by: PortFight.Fighter, row: Array, comes: Array) -> PortFight.Fighter:
	var who := int(row[1])
	var limit := int(row[3])
	if limit and living(by.side) >= limit:
		return null
	var caller := by.actor as PortFighter
	var spot: Array
	if row[4] is String:
		spot = _at_part(caller, row[4])
	else:
		spot = free_place(int(row[4]), caller, _fight.radius(who, int(row[2])))
	if not spot:
		return null
	var copy := 0                                        # the lowest number nobody of his kind has (Actor_FreeCopy)
	while _fight.fighters.any(func(f: PortFight.Fighter) -> bool: return f.id == who and f.copy == copy):
		copy += 1
	var variant := by.variant if by.variant == OF_HIS_KIND.get(by.id, -1) else 0
	var f := _fight.enlist(_folder, _mods, {who = who, copy = copy, model = int(row[2]), words = [0, 0, by.side | int(by.side == NOBODYS) << 4 | variant << 16]}, _seen)      # his caller's side, but he never leads (Cmdd0_FighterAct); one of nobody's side leads himself (Fighter_Init)
	if not f:
		return null
	f.brain = BRAIN
	var a := f.actor as PortFighter
	a.at = spot[0]
	a.heading = spot[1]
	a.wish_heading = a.heading
	a.brain = _fight.brain_for(f, BRAIN)
	if limit:
		var first: Array[int] = []
		first.assign(comes[0].map(func(n: float) -> int: return int(n)))
		for k in first.size():
			if not a.moves.has(first[k]):
				first[k] += _stories(a, who)
		a.join_in(first, float(comes[1]), true)
		if row[4] is String:
			a.lets_through = true
			_coming.append(a)
	else:
		_stories(a, who)
		a.join_in([GETS_OFF] as Array[int], 0.0, false)
		_leave_mount(caller, float(row[0]))
	return f


## Adds the movements of his set for stories. Gives what their numbers begin with.
func _stories(a: PortFighter, who: int) -> int:
	a.moves.add(_folder, GETS_OFF / PortMoves.SET, "%d_1_19" % PortPeople.file_of(who))
	return GETS_OFF / PortMoves.SET * PortMoves.SET


## The old figure is only the mount now: the rider on it is not seen any more, and it fades where it lies.
func _leave_mount(mount: PortFighter, time: float) -> void:
	mount.fade_to(0.0, MOUNT_FADES)
	var n := mount.moves.numbered(RIDER)
	if n >= 0:
		mount.paint.sizes[n] = Vector3.ONE * HIDDEN
	_mounts[mount] = time


## Living fighters of a side, those on their way in too.
func living(side: int) -> int:
	return _fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == side and f.actor.shown and not (f.actor as PortFighter).defeated).size()


## [place, direction] of a place of the room where he would touch nobody, [] = none is free (Cmdd2_FighterList, Target_HasRoomAt). which: 1 by chance, 2 one of those round a boss
## by chance, 3 both, 4 the one nearest to the target of `by`, without a target the first. newcomer: radius of somebody `by` calls, for whom he is in the way as all others are;
## below 0 = it is `by` himself who goes there.
func free_place(which: int, by: PortFighter, newcomer := -1.0) -> Array:
	var spots := []
	for k: int in [1, 2] if which == 3 else [which]:
		for n in range(PLACES[k][0], PLACES[k][1] + 1):
			spots.append(_fight._ground.entry(n))
	if which != 4:                                       # all are mixed before the first is tried, so it always takes as many random numbers
		for i in range(1, spots.size()):
			var m := PortHarm.dice(i + 1)
			var one: Array = spots[i]
			spots[i] = spots[m]
			spots[m] = one
	spots = spots.filter(func(s: Array) -> bool: return not s.is_empty())
	if which == 4 and by.target:                         # the original also sorts ten numbers behind its list, which are whatever lies there
		var to := by.target.at
		spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0].distance_squared_to(to) < b[0].distance_squared_to(to))
	var wide := by.wide if newcomer < 0 else newcomer
	for s: Array in spots:
		if wide <= 0 or _fight.fighters.all(func(f: PortFight.Fighter) -> bool: return _passes(f.actor, s[0], wide) or newcomer < 0 and f.actor == by):
			return s
	return []


## Would a body of this radius at this place not touch him? Those without a body, and those one walks through, are never in the way.
func _passes(a: PortFighter, at: Vector3, wide: float) -> bool:
	return not a.shown or a.lets_through or a.wide <= 0 or Vector2(a.at.x - at.x, a.at.z - at.z).length() >= a.wide + wide


## [place, direction] at a part of his figure, for others than the rider 80 cm under it (Script_ReadPoint). A part he has not counts as the middle of the room.
func _at_part(a: PortFighter, part: String) -> Array:
	var n := a.moves.numbered(part)
	var at := Vector3.ZERO
	if n >= 0 and n < a._is.size():
		at = PortBlows._back(a._is[n].origin)
	if part != RIDES:
		at.y += BELOW
	return [at, a.heading]
