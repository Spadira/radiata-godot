class_name PortCombo
## The leader's combo: up to five attacks for each kind of weapon, kept in flags (MenuStatusMoves_Load, _Add, _Store, MenuStatus_CheckMoves).
## Practice with the kind of weapon (variables 22 to 25) opens the attacks, the weapon says how many points they may cost together.

const NONE := 15  # four bits that stand for "no attack" in the flags
const MOST := 5  # attacks in a row
const ATTACKS := 10  # for each kind of weapon
const PRACTICE := 22  # variable of weapon kind 1, the others behind it


## {} = he has none in his hands.
static func weapon(state: PortState, data: String) -> Dictionary:
	for n: int in state.worn_by(state.leads):
		var t := PortBag.thing(data, n)
		if t and int(t.kind) == 1:
			return t
	return {}


## Kind of weapon, 1 to 4; 0 without one.
static func sort_of(t: Dictionary) -> int:
	return int(t["weapon"]["sort"]) if t else 0


## Points the weapon carries.
static func room(t: Dictionary) -> int:
	return int(t["weapon"]["m3"]) & 15 if t else 0


## CP of an attack with this kind of weapon; 255 = there is no such attack.
static func cost(data: String, sort: int, attack: int) -> int:
	var all: Array = PortBag.more(data).points.get(str(sort), [])
	return int(all[attack]) if attack >= 0 and attack < all.size() else 255


## How often he has fought with this kind of weapon, as the game counts it.
static func practice(state: PortState, sort: int) -> int:
	return state.vars[PRACTICE + sort - 1] if sort in [1, 2, 3, 4] else 0


## Practice this attack needs.
static func needs(data: String, sort: int, attack: int) -> int:
	var all: Array = PortRecords.more(data)["practice"] if PortRecords.more(data).has("practice") else []
	return int(all[sort - 1][attack]) if sort >= 1 and sort <= all.size() and attack < ATTACKS else 65536


## Has he practised enough for this attack?
static func knows(state: PortState, data: String, sort: int, attack: int) -> bool:
	return practice(state, sort) >= needs(data, sort, attack)


## CP of these attacks together.
static func sum(data: String, sort: int, chosen: Array) -> int:
	return chosen.reduce(func(s: int, n: int) -> int: return s + cost(data, sort, n), 0)


## May this attack come next?
static func fits(state: PortState, data: String, t: Dictionary, chosen: Array, attack: int) -> bool:
	var sort := sort_of(t)
	return chosen.size() < MOST and attack < ATTACKS and knows(state, data, sort, attack) and sum(data, sort, chosen) + cost(data, sort, attack) <= room(t)


## false = an empty combo is not kept.
static func store(state: PortState, sort: int, chosen: Array) -> bool:
	if not chosen or not sort in [1, 2, 3, 4]:
		return false
	for i in MOST:
		state.set_flag(PortState.COMBOS[sort - 1][i], 3, chosen[i] if i < chosen.size() else NONE)
	return true


## After another weapon was taken: what it does not carry goes. An attack that is taken out still counts, so all behind it go too, even cheap ones; a slip of the original.
static func check(state: PortState, data: String) -> void:
	var t := weapon(state, data)
	var sort := sort_of(t)
	var used := 0
	var now := state.combo(sort)
	for i in now.size():
		if now[i] >= 0:
			used += cost(data, sort, now[i])
			if used > room(t):
				state.set_flag(PortState.COMBOS[sort - 1][i], 3, NONE)


# ---- the ability

const LEVELS := 0x708              # three flags for each ability, eight for its points from the other on
const POINTS := 0xfa0  # flag of the first ability's points, eight each
const ABILITIES := 39  # how many there are
const MOST_POINTS := 160  # points at which a level is full


## Level of ability n, 0 = not learned.
static func level(state: PortState, n: int) -> int:
	return state.flag(LEVELS + 3 * (n - 1), 2) if n > 0 else 0


## What the leader has learned; what is in use is noted at the end only, as in the original (MenuAbilityList_Collect).
static func abilities(state: PortState, data: String) -> Array:
	var out := range(1, ABILITIES + 1).filter(func(n: int) -> bool: return level(state, n) > 0)
	_note(state, PortRecords.of(state, data, state.leads))
	return out


## Puts level and points of the ability in use back into the flags, where those of all others stand.
static func _note(state: PortState, r: Dictionary) -> void:
	var n := int(r.get("ability", 0))
	if n > 0:
		state.set_flag(LEVELS + 3 * (n - 1), 2, int(r["ability_level"]))
		state.set_flag(POINTS + 8 * (n - 1), 7, int(r.get("ability_points", 0)))


## Another ability instead (Ability_Choose).
static func choose(state: PortState, data: String, n: int) -> void:
	var r := PortRecords.of(state, data, state.leads)
	if not r:
		return
	_note(state, r)
	r["ability"] = 0                                     # the old one ends first: with it go HP beyond the most without it
	PortBonus.renew(state, data, state.leads)
	r["ability"] = n
	r["ability_points"] = mini(state.flag(POINTS + 8 * (n - 1), 7), MOST_POINTS)
	r["ability_level"] = mini(level(state, n), 5)
	PortBonus.renew(state, data, state.leads)
