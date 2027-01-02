class_name PortCompanion
## What a companion can do while the player leads him: attacks and spells to choose from, what they cost (CP), healing and support, the ability he uses, ornaments.
## None of it is the original's: there only Jack puts attacks together. The rules are those of the playtest (player_attacks.cpp, player_worn.cpp of its engine).
## The computer keeps the combos of the disc; its mages cast the spells they have learned.
## What was chosen stands in PortState.chosen, so it is saved: person -> {circle, select: numbers of attacks, ability; own: [ability, level, points] while another one is in use}.

const SPELL := 40                  # + k: a learned spell; 0 to 9 are the attacks of the disc
const BIG := 10                    # the spell of the disc that is prepared
const MOST := 5                    # attacks in a row
const HELPS := 3                   # places for healing and support
const HEALS := 0x17                # the effect that gives HP back
const JACKS := [1, 1, 2, 2, 3, 3, 3, 4, 4, 4]      # what his attacks cost, with each kind of weapon
const CARRIES := [[1, 4.0], [10, 6.0], [20, 8.0], [35, 10.0], [50, 11.0], [70, 12.5], [99, 15.0]]      # CP of the weapons Jack can be expected to have at a level
const FULL := 15  # most CP a weapon ever carries
const LAST := 0x131                # from here on they are creatures

static var outfit := func(_who: int) -> int: return 0      # what somebody has on; the field puts its own in. Some have other attacks in other clothes
static var _data_root := ""
static var _first := {}            # person -> level at which he begins
static var _records := {}  # person and weapon -> what own_attacks reads, kept
static var _names := {}  # names of the attacks, read once

static func _select_data(data: String) -> void:
	if _data_root != data:
		_data_root = data
		_first = {}
		_records = {}
		_names = {}



## One of the party beside the one who leads, and no creature.
static func is_one(state: PortState, who: int) -> bool:
	return who > 1 and who < LAST and who != state.leads and state.party.any(func(p: Array) -> bool: return p[0] == who)


## His level now, never below the one he begins with.
static func level_of(state: PortState, data: String, who: int) -> int:
	return maxi(PortRecords.value(state, data, who, 0x43), first_level(data, who))


## The level the disc gives him.
static func first_level(data: String, who: int) -> int:
	_select_data(data)
	if not _first.has(who):
		_first[who] = maxi(int(PortMenu.things_of(data).record(who).get("level", 1)), 1)
	return _first[who]


# ---- what the disc gives him

## His attacks as they are with what he has in his hands: {attacks: movement -> attack, combo}.
static func record(state: PortState, data: String, who: int) -> Dictionary:
	_select_data(data)
	var things := PortMenu.things_of(data)
	var worn: Array = state.worn_by(who) if state.worn.has(who) else things.record(who).get("worn", []).map(func(x: Array) -> int: return int(x[0]))
	var weapon := things.worn(worn, 1)
	var key := "%d %d %d" % [who, int(weapon["weapon"]["sort"]) if weapon else 0, outfit.call(who)]
	if not _records.has(key):
		_records[key] = things.attacks(who, PortFight.model_of(data, who, 0, outfit.call(who)), weapon)
	return _records[key]


## The number of an attack here from the number of its movement: 0 to 9, 10 for the prepared spell, -1 for anything else.
static func number(movement: int) -> int:
	return BIG if movement == PortSpell.LET_GO else movement - PortBlows.FIRST if movement >= PortBlows.FIRST and movement < PortBlows.FIRST + 10 else -1


## All hits of the attack together, in percent of his attack.
static func strength(attack: Dictionary) -> int:
	return roundi(attack["hits"].reduce(func(sum: float, h: Dictionary) -> float: return sum + float(h["power"]), 0.0) * 100)


## It is a blow or a shot (kind 0 and 1) at an enemy, and does damage.
static func _harms(attack: Dictionary) -> bool:
	return int(attack["kind"]) < 2 and int(attack["target"]) == 3 and strength(attack) > 0


## [attack, hits, strength in %] each: blows and shots that do harm, and whatever the combo of the disc has. Who has none has the big spell, or borrows Jack's first three as 1 to 3.
static func own_attacks(r: Dictionary) -> Array:
	var out := []
	var all: Dictionary = r.get("attacks", {})
	var armed := false
	for m: String in all:
		var n := number(int(m))
		if n >= 0 and n < BIG:
			armed = armed or _harms(all[m])
			if _harms(all[m]) or r["combo"].has(float(n)):
				out.append([n, all[m]["hits"].size(), strength(all[m])])
	if not armed:
		var big: Dictionary = all.get(str(PortSpell.LET_GO), {})
		if big and int(big["kind"]) < 2:
			return [[BIG, big["hits"].size(), strength(big)]]
		return [[1, 0, 0], [2, 0, 0], [3, 0, 0]]
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


## He has no attack of his own that does harm, so he uses the first three of Jack's.
static func borrows(r: Dictionary) -> bool:
	return own_attacks(r)[0].slice(1) == [0, 0]


## The combo as the disc has it.
static func own_combo(r: Dictionary) -> Array:
	var own := own_attacks(r)
	if own[0][0] == BIG:
		return [BIG]
	if borrows(r):
		return [1, 2]
	return r["combo"].filter(func(n: float) -> bool: return n >= 0).map(func(n: float) -> int: return int(n))


## {n, kind, whom, effect, value, hits, strength} each: what he has besides attacks.
static func own_helps(r: Dictionary) -> Array:
	var out := []
	for m: String in r.get("attacks", {}):
		var n := number(int(m))
		var a: Dictionary = r["attacks"][m]
		if n < 0 or int(a["kind"]) > 7 or n != BIG and int(a["kind"]) < 2:
			continue
		var effect := [0, 0]
		for h: Dictionary in a["hits"]:
			for e: Array in h["effects"]:
				if int(e[0]) == HEALS and effect[0] != HEALS or not effect[0]:
					effect = [int(e[0]), int(e[1])]
		out.append({n = n, kind = int(a["kind"]), whom = int(a["target"]), effect = effect[0], value = effect[1], hits = a["hits"].size(), strength = strength(a)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.n < b.n)
	return out


# ---- what there is to choose from

## Learned spells of a mage at this level (0 = his own level now); [] when that addition is switched off.
static func spells(state: PortState, data: String, who: int, level := 0) -> Array:
	return PortSpellList.known(who, level if level else level_of(state, data, who)) if PortExtras.spells else []


## A mage's own moves are in the list of spells too; there they grow with the level.
static func _listed(who: int, n: int, any: Array) -> bool:
	return any.size() > 0 and PortSpellList.of(who).any(func(s: Dictionary) -> bool: return s.donor == who and number(s.movement) == n)


## [attack, hits, strength] each that can be put into the combo now.
static func attacks(state: PortState, data: String, who: int) -> Array:
	var known := spells(state, data, who)
	var out := own_attacks(record(state, data, who)).filter(func(a: Array) -> bool: return not _listed(who, a[0], known))
	for s: Dictionary in known:
		if not s.heals:
			out.append([SPELL + s.k, s.hits, s.power])
	return out


## First what heals, then shields, then the rest.
static func helps(state: PortState, data: String, who: int) -> Array:
	var known := spells(state, data, who)
	var r := record(state, data, who)
	var big: bool = own_attacks(r)[0][0] == BIG
	var own := own_helps(r).filter(func(h: Dictionary) -> bool:
		return not _listed(who, h.n, known) and not (big and h.n == BIG) \
				and not (h.effect == HEALS and known.any(func(s: Dictionary) -> bool: return s.heals and s.effect == HEALS and s.whom == h.whom and s.power == h.value)))
	var as_help := func(s: Dictionary) -> Dictionary: return {n = SPELL + s.k, kind = s.kind, whom = s.whom, effect = s.effect, value = s.power if s.heals else 0, hits = s.hits, strength = s.power}
	return known.filter(func(s: Dictionary) -> bool: return s.heals).map(as_help) + own.filter(func(h: Dictionary) -> bool: return h.effect == HEALS) \
			+ known.filter(func(s: Dictionary) -> bool: return s.shield).map(as_help) + own.filter(func(h: Dictionary) -> bool: return h.effect != HEALS)


# ---- CP

## CP by strength in percent: 1 up to 80, then one more beyond 80, 110, 150, 200 and 300; 3 for what does no harm.
static func _price(power: int) -> int:
	return 3 if power <= 0 else 1 + [80, 110, 150, 200, 300].filter(func(most: int) -> bool: return power > most).size()


## CP of attack n with these attacks; Jack's price for borrowed ones, 0 for what is not there.
static func _cost_in(r: Dictionary, n: int) -> int:
	if borrows(r):
		return JACKS[n] if n >= 0 and n < JACKS.size() else 0
	for a: Array in own_attacks(r):
		if a[0] == n:
			return _price(a[2])
	return 0


## A spell gets stronger with its ranks, but costs what the first one does.
static func cost(state: PortState, data: String, who: int, n: int) -> int:
	if n < 0:
		return 0
	if n >= SPELL:
		return _price(PortSpellList.first(who, n - SPELL).power) if spells(state, data, who).any(func(s: Dictionary) -> bool: return s.k == n - SPELL) else 0
	return _cost_in(record(state, data, who), n)


## CP of several together.
static func sum(state: PortState, data: String, who: int, all: Array) -> int:
	return all.reduce(func(s: int, n: int) -> int: return s + cost(state, data, who, n), 0)


## CP a weapon of that level carries, between the points of CARRIES.
static func carries(level: int) -> float:
	for k in range(1, CARRIES.size()):
		if level <= CARRIES[k][0]:
			return CARRIES[k - 1][1] + (CARRIES[k][1] - CARRIES[k - 1][1]) * (maxi(level, 1) - CARRIES[k - 1][0]) / float(CARRIES[k][0] - CARRIES[k - 1][0])
	return 15.0


## All spells learned that do harm, one after the other; those around himself only if there is nothing else.
static func in_turn(state: PortState, data: String, who: int, level := 0) -> Array:
	var known := spells(state, data, who, level)
	for around: bool in [false, true]:
		var fit := known.filter(func(s: Dictionary) -> bool: return not s.heals and s.shield == around).map(func(s: Dictionary) -> int: return SPELL + s.k)
		if fit:
			return fit.slice(0, MOST)
	return []


## What his weapon carries. At the level he begins with it is what the combo of the disc costs; from there it grows towards 15 as Jack's weapons do. Learned spells always fit.
static func limit(state: PortState, data: String, who: int, level := 0) -> int:
	var begins := first_level(data, who)
	if not level:
		level = level_of(state, data, who)
	var full := 0
	var mage := PortExtras.spells and not PortSpellList.of(who).is_empty()
	if mage:
		for n: int in in_turn(state, data, who, begins):
			full += _price(PortSpellList.first(who, n - SPELL).power)
	var r := record(state, data, who)
	if not full:
		for n: int in own_combo(r):
			full += _cost_in(r, n)
	if not full:
		full = own_attacks(r).map(func(a: Array) -> int: return _cost_in(r, a[0])).min()
	full = maxi(full, 3 if mage else 1)
	var most := full
	var then := carries(begins)
	if full < FULL and then < FULL:
		most = maxi(full, int(full + (FULL - full) * (carries(level) - then) / (FULL - then) + 0.5))
	var learned := 0
	for n: int in in_turn(state, data, who, level):
		learned += _price(PortSpellList.first(who, n - SPELL).power)
	return maxi(most, learned)


# ---- what was chosen

## What was chosen for him: what = "circle" (combo), "select" (support), "ability" or "own".
static func _kept(state: PortState, who: int, what: String) -> Array:
	return (state.chosen.get(who, {}) as Dictionary).get(what, [])


## Whether the player has chosen something of his own there.
static func is_chosen(state: PortState, who: int, what := "circle") -> bool:
	return not _kept(state, who, what).is_empty()


## An empty choice = as the game has it.
static func choose(state: PortState, who: int, what: String, all: Array) -> void:
	var of: Dictionary = state.chosen.get_or_add(who, {})
	if all:
		of[what] = all.duplicate()
	else:
		of.erase(what)


## The combo. What is not there now, or is too much for the weapon, is passed over but stays chosen. by_hand: the player leads him.
static func combo(state: PortState, data: String, who: int, by_hand := true) -> Array:
	if by_hand and is_chosen(state, who):
		var can := attacks(state, data, who).map(func(a: Array) -> int: return a[0])
		var left := limit(state, data, who)
		var out := []
		for n: int in _kept(state, who, "circle"):
			if n in can and cost(state, data, who, n) <= left:
				left -= cost(state, data, who, n)
				out.append(n)
		if out:
			return out
	var turn := in_turn(state, data, who)
	if turn:
		return turn
	var own := own_combo(record(state, data, who))
	return own if own else [attacks(state, data, who)[0][0]]


## Healing and support in their places; without a choice the first three there are.
static func support(state: PortState, data: String, who: int) -> Array:
	var all := helps(state, data, who).map(func(h: Dictionary) -> int: return h.n)
	if is_chosen(state, who, "select"):
		return _kept(state, who, "select").filter(func(n: int) -> bool: return n in all)
	return all.slice(0, HELPS)


## Name and explanation of one of his attacks, spells or helps.
static func called(state: PortState, data: String, who: int, n: int) -> Array:
	if n >= SPELL:
		for s: Dictionary in spells(state, data, who):
			if s.k == n - SPELL:
				return ["%s Lv.%d" % [PortSpellList.called(data, s), s.rank], about(s)]
		return ["", ""]
	if borrows(record(state, data, who)) and n >= 1 and n <= 3:
		return PortComboPage.called(data, 1, n - 1)
	var w := words(data, who, 11 if n == BIG else n)
	return w if w[0] else ["Attack %d" % (n + 1), ""]


## Explanation of a learned spell.
static func about(s: Dictionary) -> String:
	var what: String = s.what.left(1).to_upper() + s.what.substr(1)
	return "%s.\n%s%d%% of HP" % [what, "Restores ", s.power] if s.heals else "%s.\n%sPower %d%%" % [what, "%s. " % PortSpellList.ELEMENTS[s.element] if PortSpellList.ELEMENTS[s.element] else "", s.power]


## [name, explanation] of an attack as the disc has it; ["", ""] when it has none there.
static func words(data: String, who: int, place: int) -> Array:
	_select_data(data)
	if not _names:
		_names = PortRecords._read(data, "attack_names.json")
	for sheet: String in _names.get(str(who), {}):
		var all: Array = _names[str(who)][sheet]
		if place >= 0 and 2 * place + 1 < all.size() and all[2 * place]:
			return [str(all[2 * place]), str(all[2 * place + 1])]
	return ["", ""]


# ---- the ability: his own, or one Jack has learned, at Jack's level

## The ability he was born with, also while he uses another one.
static func own_ability(state: PortState, data: String, who: int) -> int:
	var own := _kept(state, who, "own")
	return own[0] if own else int(PortRecords.of(state, data, who).get("ability", 0))


## What he can choose from: his own first, then those Jack has learned.
static func abilities(state: PortState, data: String, who: int) -> Array:
	var own := own_ability(state, data, who)
	var out := range(1, PortCombo.ABILITIES + 1).filter(func(n: int) -> bool: return n != own and learned(state, data, n) > 0)
	if own:
		out.push_front(own)
	return out


## Jack's level in it; the one he uses is noted in the flags only when he changes it.
static func learned(state: PortState, data: String, n: int) -> int:
	var jack := PortRecords.of(state, data, state.leads)
	return mini(maxi(PortCombo.level(state, n), int(jack["ability_level"]) if jack and int(jack["ability"]) == n else 0), 5)


## Level of ability n when he uses it: his own one has his, the others have Jack's.
static func ability_level(state: PortState, data: String, who: int, n: int) -> int:
	if n != own_ability(state, data, who):
		return learned(state, data, n)
	var own := _kept(state, who, "own")
	return own[1] if own else int(PortRecords.of(state, data, who).get("ability_level", 0))


## Changes the ability he uses.
static func use_ability(state: PortState, data: String, who: int, n: int) -> void:
	var of: Dictionary = state.chosen.get_or_add(who, {})
	if n == own_ability(state, data, who):
		of.erase("ability")
	else:
		of["ability"] = [n]
	_take_ability(state, data, who, false)


## While a fight is counted up everybody has their own again: what they learn by it is theirs, and Jack learns theirs from them.
static func rest(state: PortState, data: String, own: bool) -> void:
	for p: Array in state.party:
		if state.chosen.has(p[0]) and is_one(state, p[0]):
			_take_ability(state, data, p[0], own)


## Who is not with the party has his own ability: called when he leaves, for whoever does not stand on Jack's side in a fight, and once after loading.
static func gives_back(state: PortState, data: String, who: int) -> void:
	if state.chosen.get(who, {}).has("own"):
		_take_ability(state, data, who, true)


## He is with the party again: what was chosen for him before counts again.
static func comes_back(state: PortState, data: String, who: int) -> void:
	if state.chosen.has(who) and is_one(state, who):
		_take_ability(state, data, who, false)


## Puts the chosen ability into his record, where fights and pages look; own = back to his own one. His own is kept in "own" meanwhile. A chosen one Jack has lost ends as well.
static func _take_ability(state: PortState, data: String, who: int, own: bool) -> void:
	var r := PortRecords.of(state, data, who)
	var of: Dictionary = state.chosen.get(who, {})
	if not r or not of:
		return
	var wish: int = of.get("ability", [0])[0]
	if own or not wish or learned(state, data, wish) == 0:
		if of.has("own"):
			r["ability"] = of["own"][0]
			r["ability_level"] = of["own"][1]
			r["ability_points"] = of["own"][2]
			of.erase("own")
	else:
		if not of.has("own"):
			of["own"] = [int(r["ability"]), int(r["ability_level"]), int(r.get("ability_points", 0))]
		r["ability"] = wish
		r["ability_level"] = learned(state, data, wish)
	PortBonus.renew(state, data, who)


# ---- ornaments

## What can go into a line: [thing, whose pocket, worn] each. His own ones that are not meant to be left behind, what the leader has in the bag, and what is lent to somebody who is not here.
static func ornaments(state: PortState, data: String, who: int) -> Array:
	tidy(state, data)
	var out := []
	var add := func(whose: int, fits: Callable) -> void:
		for e: Array in PortBag.entries(state, data, whose):
			if int(PortBag.thing(data, e[0]).get("kind", 0)) == 3 and fits.call(e):
				out.append([e[0], whose, whose == who and e[2]])
	add.call(who, func(e: Array) -> bool: return e[2] or not PortBag.marked_at(state, data, who, e[0], e[3]))
	add.call(state.leads, func(e: Array) -> bool: return not e[2])
	for other: int in state.lent:
		if other != who and not is_one(state, other):
			# An absent companion can own another copy of the same ornament.
			var left: Dictionary = state.lent[other].duplicate()
			add.call(other, func(e: Array) -> bool:
				if left.get(e[0], 0) <= 0:
					return false
				left[e[0]] -= 1
				return true)
	return out


## Puts this one on in the place of the old one (0 = the free line). false = he has no room for it.
static func put_on(state: PortState, data: String, who: int, old: int, n: int, whose: int) -> bool:
	if whose != who:
		if whose != state.leads and (is_one(state, whose) or state.lent.get(whose, {}).get(n, 0) <= 0):
			return false
		if not PortBag.has_room(state, data, who, n) or not PortBag.takes(state, data, who, n):
			return false
		if not PortBag.take_piece(state, whose, n, whose != state.leads and state.wears(whose, n) > 0):
			return false
		PortBonus.renew(state, data, whose)
		_note(state, whose, n, -1)
		PortBag.add(state, data, who, n, 1)
		_note(state, who, n, 1)
	if old:
		PortBag.put_on(state, who, old, -1)
	PortBag.put_on(state, who, n, 1)
	tidy(state, data)
	PortBonus.renew(state, data, who)
	return true


## Off with it; what was lent goes back into the leader's bag.
static func take_off(state: PortState, data: String, who: int, n: int) -> void:
	PortBag.put_on(state, who, n, -1)
	tidy(state, data)
	PortBonus.renew(state, data, who)


## Counts what the leader has lent him: `by` more or less of thing n.
static func _note(state: PortState, who: int, n: int, by: int) -> void:
	if who == state.leads:
		return
	var of: Dictionary = state.lent.get_or_add(who, {})
	of[n] = maxi(int(of.get(n, 0)) + by, 0)
	if not of[n]:
		of.erase(n)
	if not of:
		state.lent.erase(who)


## What is lent and no longer worn goes back into the bag; without room there it stays where it is.
static func tidy(state: PortState, data: String) -> void:
	for who: int in state.lent.keys():
		for n: int in state.lent[who].keys():
			while state.lent.get(who, {}).get(n, 0) > state.wears(who, n) and PortBag.has_room(state, data, state.leads, n) and PortBag.takes(state, data, state.leads, n):
				var there := PortBag.take_piece(state, who, n, false)
				_note(state, who, n, -1)
				if there:
					PortBag.add(state, data, state.leads, n, 1)
