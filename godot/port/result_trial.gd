class_name PortResultTrial
## For checks: a fight in which there is as much to tell afterwards as in the state of the original it is laid beside.

const ROOM := 0x142                # where the fight is
const FOES := [1020, 1020]         # creatures
const TEACHES := 8                 # record field "ability" of the companion the leader learns from
const THINGS := [[578, 1], [901, 3], [586, 1], [582, 1], [300, 1], [319, 1], [321, 1], [578, 1]]      # what was found
const PARTY := [[2, 0], [8, 0], [47, 0]]      # who comes along when the saved game has fewer than two companions: the third fighter has something to teach
const FITS := 2                    # so many of them have room


## Starts it with the party as it is; with PARTY if there are not enough of them.
static func begin(field: PortField) -> void:
	if field.state.party.size() < 2:
		field.state.party = PARTY.duplicate(true)
	field.people.days.back = field.people.room
	field.people.days.fight = {room = ROOM, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: int in FOES:
		field.people.days.against(who, place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	field.people.days.fighting = true


## Before it is won: all of the leader's party are about to reach a level or something else, and the bag is nearly full.
## played = only what earlier fights have brought is set, one fight short of the next step; practice, link, experience and things have to come from the fight itself.
static func fill(field: PortField, experience := 365, dagols := 298, played := false) -> void:
	var s := field.state
	var data := field.data
	var rewards := field.rewards
	if not played:
		rewards.experience = experience
		rewards.dagols = dagols
		rewards.things = THINGS.map(func(x: Array) -> Array: return [x[0], x[1], 0])
	var kind := int(field.fight.led.values.weapon["weapon"]["sort"]) if field.fight.led.values.weapon else 0
	if kind in [1, 2, 3, 4]:                             # one more opponent: a new attack, and master of the kind
		var limits: Array = PortRecords.more(data)["practice"][kind - 1]
		s.vars[PortRewards.PRACTICE + kind - 1] = int(limits[-2]) - 1
		if not played:
			rewards.practice[kind - 1] = int(limits[-1]) - int(limits[-2]) + 1
		s.flags[PortRewards.MASTER + kind - 1] = 0
	for i in 2:
		s.flags[PortRewards.LINK_LESSON + i] = 0
	s.set_flag(PortRewards.LINK_COUNT, 7, PortRewards.LINK_EVERY - 1)
	for k in 16:
		s.flags[PortRewards.LINKS + k] = 0
	var n := 0
	for f in field.fight.fighters:
		if f.side and not played:                        # what they drop by chance would come on top of THINGS
			(f.actor as PortFighter).robbed = true
		if f.side or f.id >= PortRecords.PEOPLE:
			continue
		var r := PortRecords.of(s, data, f.id)
		if n < 2:                                        # these two rise, and so do their abilities
			var level := int(r["level"])
			r["experience"] = PortRecords.needs(data, int(r["curve"]), level + 1) - (1 if played else 20)
			r["ability"] = [3, 5][n]
			r["ability_level"] = [1, 4][n]
			r["ability_points"] = [6, 12][n]
		if n == 2:                                       # his ability is learned
			r["ability"] = TEACHES
			r["ability_level"] = 1
			r["ability_points"] = 0
			r["links"] = PortRewards.LEARNS_AFTER - 1
			s.set_flag(PortRewards.ABILITIES + (TEACHES - 1) * 3, 2, 0)
			if not played:
				(f.actor as PortFighter).was_linked = true
		n += 1
	if played:
		return
	var bag: Dictionary = s.things[s.leads]
	for x: Array in THINGS:
		bag.erase(x[0])
	for k in range(1, 1000):                             # so full that only the first two have room
		var taken := PortBag.places(s, data, s.leads)
		if taken == PortBag.PLACES - FITS:
			break
		if taken < PortBag.PLACES - FITS:
			PortBag.add(s, data, s.leads, 579 if PortBag.single(data, 579) else 1, 1)
		else:
			var last: int = bag.keys().filter(func(m: int) -> bool: return not PortBag.important(data, m) and not s.wears(s.leads, m))[-1]
			PortBag.add(s, data, s.leads, last, -1)
