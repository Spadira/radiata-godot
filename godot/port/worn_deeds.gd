class_name PortWornDeeds
## What things worn do outside of fights besides adding to values (bonus.gd): the Power Stone gives HP for the way that is walked, the staff of person 45 changes her name and clothes with the hour,
## the Magic Mirror is told to the scripts of the new day.
## EffectOf_WalkHeal_Tick, EffectOf_Cornelia_Tick, EffectOf_Tsuchinoko_Start and number 130 of Effect_Start.

const MIRROR := 119                # effect: rare creatures lie in twice as many places
const WALK_HEALS := 120            # effect: HP for the way; its value is the way for one
const TWO_NAMES := 130             # effect: person 45 is another one by night
const MIRROR_WORN := 0x392         # flag: somebody wears the mirror
const FIGHTS := 0xdc               # flag: a fight is on
const STANDS := 0x63               # flag: the clock stands
const SHE := 45                    # who has two names
const LOOKS := {1: ["Cornelia", 0x17f], 3: ["Rachel", 0x223]}      # number of her clothes -> her name in them, and the thing that belongs to it

var _gone := {}                    # [who, thing, which of several equal ones] -> way since his last HP. It belongs to the thing: what else is put on or taken off does not touch it


## One round of the field. way: how far the one who is led has gone in it.
func step(people: PortPeople, way: float) -> void:
	var state := people.state
	var stands := state.flags[0] or state.flags[STANDS]
	var walks := {}
	for member: Array in state.party:
		var who: int = member[0]
		var worn := state.worn_by(who)
		for i in worn.size():
			var key := [who, worn[i], worn.slice(0, i).count(worn[i])]
			match effect_of(people.data, worn[i]):
				WALK_HEALS:
					var far: float = _gone.get(key, 0.0) + way
					if not stands and far >= float(PortBag.thing(people.data, worn[i])["value"]):
						var r := PortRecords.of(state, people.data, who)
						r["hp"] = clampi(int(r["hp"]) + 1, 0, PortRecords.most_hp(r))
						far = 0.0                            # what was walked beyond that is lost
					walks[key] = far
				TWO_NAMES:
					if who == SHE and not state.flags[FIGHTS]:
						_by_hour(people)
	_gone = walks


## Number of the effect of a thing for as long as it is worn, 0 = none.
static func effect_of(data: String, thing: int) -> int:
	var e := int(PortBag.thing(data, thing).get("effect", 0))
	return e & 0xfff if e >> 12 == PortBonus.FROM_THINGS else 0


## By day she is the one, by night the other; only a change does something.
static func _by_hour(people: PortPeople) -> void:
	var hour := people.state.clock % PortState.DAY / PortState.HOUR
	var look := 1 if hour >= PortBonus.MORNING and hour < PortBonus.EVENING else 3
	var one: PortPeople.One = people.ones.get(SHE)
	if one and one.clothes != look:
		show_as(people, look)


## Name, clothes (seen when her figure is made the next time) and the thing that belongs to them, if she has it. look: a key of LOOKS.
static func show_as(people: PortPeople, look: int) -> void:
	var one: PortPeople.One = people.ones.get(SHE)
	var r := PortRecords.of(people.state, people.data, SHE)
	if not one or not r:
		return
	one.clothes = look
	r["name"] = LOOKS[look][0]
	call_her(people)
	people.days.wear(SHE, 2, LOOKS[look][1] | 1 << 16)


## Puts the name of her record where the names of all people are looked up. Also after a game was loaded or begun.
static func call_her(people: PortPeople) -> void:
	var name: String = people.state.records.get(SHE, {}).get("name", LOOKS[1][0])
	people.names[str(PortPeople.file_of(SHE))] = name
	PortMenu.call_as(people.data, SHE, name)


## Tells the scripts whether the leader or somebody of the party wears the mirror.
static func tell_mirror(state: PortState, data: String) -> void:
	var with := [state.leads] + state.party.map(func(p: Array) -> int: return p[0])
	state.flags[MIRROR_WORN] = int(with.any(func(who: int) -> bool:
		return state.worn_by(who).any(func(n: int) -> bool: return effect_of(data, n) == MIRROR)))


## Command d5: an effect a script gives. Only the two names are done here. true = that was it.
static func ordered(people: PortPeople, effect: int, value: int, whom: int) -> bool:
	if effect & 0xfff != TWO_NAMES or effect >> 12 != PortBonus.FROM_THINGS or whom != SHE or not value in [1, 2]:
		return false
	show_as(people, 1 if value == 1 else 3)
	return true
