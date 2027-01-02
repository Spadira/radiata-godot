class_name PortFightEnd
## When a fight is over, and how: the rules of command 16. FightEnd_Test, EndByNumber and EndByRule_Test of the game, and running away.

const WON := 0x100                 # the result is one of these and the number of the rule that was met
const LOST := 0x200  # rule for losing
const THIRD := 0x300  # rule for neither
const DEFEATED := 0x400            # the player's own fighter; in the original the game is over
const FLED := 0x8000  # added when one side has run away
const USUAL := [[12, 0], [5, 0], [0, 0]]      # a duel with somebody: to lose it is not the end
const WILD := [[12, 0], [0, 0], [36, 0]]      # against creatures
const TIMED := [4, 13, 14, 15, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]  # rules that also end by the time
const WEAK := {32: 1, 33: 10, 34: 161, 35: 159}      # rules about the HP of one person, in percent
const LEFT := 30                   # variable of the scripts: how much time is left
const RUNS_FOR := 60  # rounds from the order to flee until they are gone
const SHORT := 0xffff              # the lessons count in 16 bits

var rules := USUAL                 # won, lost, third: [number, value] each
var time := 0.0  # rounds of this fight
var fled := {}                     # fighter -> true
var _runs := {}                    # fighter -> rounds left
var _side_fled := false            # a whole side has run away; it is noted by whatever rule asks for it (+54 of the fight)


## what: [number of the rule, its value] for won, lost and third.
func _init(what: Array = USUAL) -> void:
	rules = what


## One round. 0 = goes on.
func step(fight: PortFight) -> int:
	if fight.is_held():
		return 0
	if fight.still <= 0:
		time += 1
	_run(fight)
	for i in 3:
		if rules[i][0] and _met(rules[i][0], rules[i][1], fight):
			return (i + 1) * 0x100 + rules[i][0] + (FLED if _side_fled else 0)
	return DEFEATED if fight.lost() else 0


## Has this fight a limit of time?
func has_limit() -> bool:
	return rules.any(func(r: Array) -> bool: return r[0] in TIMED)


## What is left of the time, for the scripts: that of the last rule which was asked, below 0 when it is overdue; 0 without a limit (EndByTime_Test).
func left() -> int:
	var rest := 0
	for r: Array in rules:
		if r[0] in TIMED:
			rest = int(r[1] - time)
			if rest <= 0:                                # that one is fulfilled, the next is not asked any more
				break
	return rest


## Somebody and all of their side run towards the nearest wall for a second, straight on in that direction wherever they get to, and are gone; nothing hits them on the way (FleeBrain_Update).
## In the original only the Flee Ball does it, by chance: call it when it worked. false = not in this fight.
func flee(fight: PortFight, side: int) -> bool:
	if not may_flee(side):
		return false
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if f.side != side or _left(f) or fled.has(f) or _runs.has(f):
			continue
		_runs[f] = RUNS_FOR
		if a.defeated:                                   # he stays where he lies, but counts as fled after the same second (Effect_Start asks nobody whether he lives)
			continue
		a.untouchable = true
		a.brain = null
		a.halt()                                         # one way of walking at a time: whom he was going up to is forgotten (Movement_Ahead)
		var to := edge(fight._ground, a.at)
		a.walk_ahead(1.0, atan2(to.x - a.at.x, to.z - a.at.z) if to.is_finite() else a.heading, PortFighter.ROUND_OTHERS)
	return true


## Only where one of the rules knows of it (FightEnd_AddCondition). A third side is only meant by 12, "all others".
func may_flee(side: int) -> bool:
	var knows := [[5, 6, 36], [7, 11, 12, 36], [12]][mini(side, 2)] as Array
	return rules.any(func(r: Array) -> bool: return r[0] in knows)


## The same, asked for the figure.
func runs_away(who: PortFighter) -> bool:
	return _runs.keys().any(func(f: PortFight.Fighter) -> bool: return f.actor == who)


## Is he running away just now?
func runs(f: PortFight.Fighter) -> bool:
	return _runs.has(f)


## The nearest wall of the floor one stands in front of (Room_NearestEdge).
static func edge(ground: PortGround, at: Vector3) -> Vector3:
	var best := INF
	var found := Vector3.INF
	for p: Dictionary in ground.pieces:
		if p.off or p.layer:
			continue
		for w: PackedFloat32Array in p.walls:
			var a := Vector2(w[0], w[1])
			var b := Vector2(w[2], w[3])
			var me := Vector2(at.x, at.z)
			if (b - a).cross(me - a) < 0:                # stands behind it
				continue
			var q := Geometry2D.get_closest_point_to_segment(me, a, b)
			if q.distance_to(me) < best:
				best = q.distance_to(me)
				found = Vector3(q.x, at.y, q.y)
	return found


## One round of those who run; when their second is over they count as fled, and run on for as long as they are seen (FleeBrain_Update).
func _run(_fight: PortFight) -> void:
	for f: PortFight.Fighter in _runs.keys():
		# FighterTask_ActorGone removes a scripted departure before its brain can finish.
		if _left(f):
			_runs.erase(f)
			continue
		_runs[f] -= 1
		if _runs[f] <= 0:
			_runs.erase(f)
			fled[f] = true


## Defeated and out of the picture.
func _gone(f: PortFight.Fighter) -> bool:
	return (f.actor as PortFighter).gone


## Taken out of the fight without a defeat: he is asked for nothing any more.
func _left(f: PortFight.Fighter) -> bool:
	return _gone(f) and not (f.actor as PortFighter).defeated


## EndIfGone_Test first calls Fighters_KeepPeople (203b6a50), before selecting sides or leaders.
func _person(f: PortFight.Fighter) -> bool:
	return f.id >= 0 and f.id < 2000


## All of these are defeated; nobody at all counts as well.
func _all_gone(fight: PortFight, which: Callable) -> bool:
	return fight.fighters.all(func(f: PortFight.Fighter) -> bool: return not _person(f) or not which.call(f) or _gone(f))


## All of these have run away, the defeated too; nobody at all does not count (EndIfGone_Test).
func _all_fled(fight: PortFight, which: Callable) -> bool:
	var there := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return _person(f) and which.call(f) and not _left(f))
	if there.is_empty() or not there.all(func(f: PortFight.Fighter) -> bool: return fled.has(f)):
		return false
	_side_fled = true
	return true


## Is one of these true? All are asked, for each may note something.
func _any(what: Array) -> bool:
	return true in what


## What the rules call the defeat of the player's fighter: the leader of the party is gone, also while the player leads somebody else, or the one who is led is and nobody could take over.
## Only a fight that has no such rule goes on without the leader of the party, who may be brought back in it.
func _player_down(fight: PortFight) -> bool:
	var head := fight.head()
	return fight.lost() or head != null and _gone(head)


## Rule n with value v: is it fulfilled in this round? Rules 1 to 15 and 36 look at sides and time, 32 to 35 at the HP of one person, 16 to 31 and 37 at how the leader fights (fight_notes.gd).
func _met(n: int, v: int, fight: PortFight) -> bool:
	var ours := func(f: PortFight.Fighter) -> bool: return f.side == 0
	var theirs := func(f: PortFight.Fighter) -> bool: return f.side == 1
	var others := func(f: PortFight.Fighter) -> bool: return f.side != 0
	var our_heads := func(f: PortFight.Fighter) -> bool: return f.side == 0 and f.leads
	var their_heads := func(f: PortFight.Fighter) -> bool: return f.side == 1 and f.leads
	var over := v <= time
	match n:
		1: return _all_gone(fight, ours)
		2: return _all_gone(fight, theirs)
		3: return _player_down(fight)
		4: return over
		5: return _any([_all_gone(fight, our_heads), _all_fled(fight, ours)])
		6: return _all_fled(fight, ours)
		7: return _all_fled(fight, theirs)
		8: return _all_gone(fight, their_heads)
		9: return _all_gone(fight, others)
		10: return _all_gone(fight, our_heads)
		11: return _any([_all_gone(fight, their_heads), _all_fled(fight, their_heads)])
		12: return _any([_all_gone(fight, others), _all_fled(fight, others)])
		13: return over or _all_gone(fight, others)
		14: return over or _player_down(fight)
		15: return over or _all_gone(fight, others) or _player_down(fight)
		32, 33, 34, 35:
			for f in fight.fighters:
				if f.id == WEAK[n] and not _left(f):  # Actor_Find mask zero accepts any copy
					return f.values.most_hp() <= 0 or int(f.values.record["hp"]) * 100 < (v & 0xff) * f.values.most_hp()
		36: return _any([_all_fled(fight, ours), _all_fled(fight, theirs)])
	# Rule 16 also adds a separate side condition, even without a damage tracker.
	if n == 16 and _all_gone(fight, others):
		return true
	var a: PortFighter = fight.led.actor if fight.led else null
	if not a or not a.notes:                                      # nobody notes: what does not ask for them still holds
		return n in TIMED and over or n in [21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 37] and _player_down(fight)
	var did := a.notes
	match n:
		16: return did.lost_hp
		17: return did.blast
		18: return did.broke >= v & SHORT and _done(a)
		19: return did.after_guard >= v & SHORT and _done(a)
		20: return did.most >= v & SHORT and _done(a)
		21: return over or did.missed or did.volty_missed or _player_down(fight)
		22, 23, 24, 25, 26, 27, 28, 29, 30, 31: return _any([over, did.other_than(n - 22) and _done(a), _player_down(fight)])
		37: return did.was_blasted or _player_down(fight)
	return false


## Such a rule takes back his wish for the next blow, and waits until this one is over.
func _done(a: PortFighter) -> bool:
	a.goes_on_no_more()
	return a.state() != 13  # EndByRule_Test also waits for ordered attacks.
