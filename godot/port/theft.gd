class_name PortTheft
## Stealing, effect 21 of a blow: an enemy takes a thing out of the leader's bag, one of Jack's side takes what the enemy would leave behind.
## Effect_Start (case 21), Steal_Works, Thief_PickItem, Stats_PickPersonItem, Stats_PickCreatureItem and Body_AddItem of the game.
## A stolen thing does not come back, not even when the thief is beaten. Things of the story cannot be stolen: they lack the mark for it, and so do most others.

const PROTECTS := 75               # effect: percent that a theft fails
const BETTER := 125                # effect: steals more easily
const NEEDED := 100                # of the roll
const MOST := 5                    # so many things are noted at one fighter, until they have been spoken of
const CAN_BE := 2                  # bit of the "word" of a thing: can be stolen (the same bit of its "bits" says that it can be used outside of fights)
const BY_CHANCE := 6               # bits of a thing somebody has: may be left behind


## A blow with this effect has hit. by: the thief, for a missile who sent it; strength: third number of the effect. true = something was stolen.
static func tries(by: PortFighter, on: PortFighter, strength: float) -> bool:
	var state: PortState = on.links.state if on.links else null
	if not state or not by or PortHarm.dice(100) < int(on.effects.much(PROTECTS)):
		return false
	if int(10 * (strength + by.effects.much(BETTER))) + PortHarm.dice(90) + by.values.ailing - on.values.resistance < NEEDED:
		return false
	var data := on.links.data
	if by.side and on.side == 0 and on.id == state.leads and on.copy == 0:
		return _from_leader(on, state, data)
	if by.side == 0 and on.side:
		return _from_enemy(by, on, state, data)
	return false


## Out of the leader's bag, one piece of anything that is not in use and can be stolen, each line with the same chance. He says so himself.
static func _from_leader(on: PortFighter, state: PortState, data: String) -> bool:
	var all := PortBag.entries(state, data, state.leads).filter(func(e: Array) -> bool: return not e[2] and int(PortBag.thing(data, e[0]).get("word", 0)) & CAN_BE)
	if not all or on.stolen.size() >= MOST:
		return false
	var n: int = all[PortHarm.dice(all.size())][0]
	PortBag.add(state, data, state.leads, n, -1)        # with an equal piece worn nothing may go out: a fault of the original too (002e02f0), left as it is
	on.stolen.append(n)
	on.calls_out(PortCalls.ROBBED)
	return true


## What the enemy has with it goes into the leader's bag, once from each; then it leaves nothing by chance any more. The thief says so.
static func _from_enemy(by: PortFighter, on: PortFighter, state: PortState, data: String) -> bool:
	var n := thing_of(on, state, data)
	if on.robbed or not n or by.stolen.size() >= MOST or PortBag.add(state, data, state.leads, n, 1) < 1:
		return false
	on.robbed = true
	by.stolen.append(n)
	by.calls_out(PortCalls.STOLE)
	return true


## Stats_PickPersonItem gives each marked bag entry one chance, including duplicate equipment.
static func _marked_entries(state: PortState, data: String, who: int) -> Array:
	var choices := []
	if not state.marks.get(who, {}):
		return choices
	var seen := {}
	for n: int in PortBag.lying(state, data, who):
		var slot: int = seen.get(n, 0)
		if slot in PortBag.marked(state, who, n):
			choices.append(n)
		seen[n] = slot + 1
	return choices


## The one thing somebody has with them that may be stolen or, from a person, be left by luck; chosen once for the fight. Not what comes in pieces: records and what raises a value for good. 0 = none.
static func thing_of(a: PortFighter, state: PortState, data: String) -> int:
	if a.has_along < 0:
		var pieces: Array = PortRecords.more(data)["by_piece"]
		var all: Array = []
		if a.values.creature:
			all = a.values.record.get("leaves", []).filter(func(x: Array) -> bool: return int(x[2]) & BY_CHANCE != 0).map(func(x: Array) -> int: return int(x[0]))
		else:
			all = _marked_entries(state, data, a.id)
		all = all.filter(func(n: int) -> bool: return not float(n) in pieces)
		a.has_along = all[PortHarm.dice(all.size())] if all else 0
	return a.has_along
