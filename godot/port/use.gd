class_name PortUse
## Using a thing (MenuItemList_Collect, MenuItemWhom_CanUse, Item_WouldHelp, MenuItemWhom_Apply, Effect_Start with the source "thing").
## Outside of fights it is done at once; what it does in a fight is only told here (in_fight), the fight's own menu will do it.

const USED := 0x1b5                # flag: the last thing left by being thrown away, not by being used
const ONLY := 68                   # variable: the only thing that can be used or thrown away
const BOOK := 6  # kind: teaches a command
const TO_READ := 4  # kind: pages to read
const RAISES := {44: "atk", 46: "def", 47: "eva", 48: "luk"}  # effect -> value it raises for good
const WHOM := ["nobody", "one, for good", "one of the party", "one enemy", "the whole party", "all enemies"]  # for whom, by the number in the thing
const DOWN := 10                   # among the ailments: defeated
const TIMED := {56: "HP slowly", 61: "no ailments"}  # effects only fights have


## For whom it is, a number into WHOM.
static func _whom(t: Dictionary) -> int:
	return int(t.bits) >> 3 & 7


## Raises a value for good (all but the books, which have the same number for whom).
static func raises(data: String, n: int) -> bool:
	var t := PortBag.thing(data, n)
	return _whom(t) == 1 and int(t.kind) != BOOK


## Now, by where it may be used: 1 only outside of a fight, 2 only in one, 3 both.
static func can(state: PortState, data: String, n: int, fighting := false) -> bool:
	var t := PortBag.thing(data, n)
	return t and (int(t.bits) >> 1 & 3) & (2 if fighting else 1) != 0 and state.vars[ONLY] in [0, n]


## Why it cannot be used, in plain words of our own.
static func why_not(state: PortState, data: String, n: int, fighting := false) -> String:
	var t := PortBag.thing(data, n)
	if not t:
		return ""
	if not state.vars[ONLY] in [0, n]:
		return "Cannot be used now"
	match int(t.bits) >> 1 & 3:
		0: return "Equipment" if int(t.kind) in [1, 2, 3] else "For the phonograph" if int(t.kind) == 5 else "Cannot be used"
		1: return "Not in a fight" if fighting else ""
		2: return "" if fighting else "Only in a fight"
	return ""


## For the whole party, or all enemies.
static func for_all(data: String, n: int) -> bool:
	return _whom(PortBag.thing(data, n)) in [4, 5]


## A book with pages.
static func readable(data: String, n: int) -> bool:
	return int(PortBag.thing(data, n).get("kind", 0)) == TO_READ


## Is it of any use to them?
static func helps(state: PortState, data: String, who: int, n: int, party: Array = []) -> bool:
	var t := PortBag.thing(data, n)
	if int(t.kind) == BOOK:
		return PortGoods.word(data, n) >= 50 or not state.flags[PortGoods.LEARNED + PortGoods.word(data, n)]
	match _whom(t):
		1, 2: return _would(state, data, who, int(t.effect) & 0xfff)
		4: return party.any(func(x: int) -> bool: return _would(state, data, x, int(t.effect) & 0xfff))
	return true


## Would this effect change anything for them? Healing needs a wound, a cure the right ailment, raising a value below the most.
static func _would(state: PortState, data: String, who: int, effect: int) -> bool:
	var r := PortRecords.of(state, data, who)
	if not r:
		return false
	var ill := int(r.get("ailment", 0))
	if ill == DOWN:
		return effect == 124
	var hurt := int(r["hp"]) != PortRecords.most_hp(r)
	match effect:
		22, 23: return hurt
		92: return hurt or int(PortRecords.of(state, data, state.leads).get("volty", 0)) != 100
		19: return ill != 0
		49: return int(r["hp_most"]) != int(r["hp_limit"])
		51, 52: return RAISES.values().any(func(k: String) -> bool: return int(r[k]) != 999)
	if effect >= 10 and effect <= 18:
		return ill == effect - 9
	return RAISES.has(effect) and int(r[RAISES[effect]]) != 999


## Uses it on these and takes it away if it is used up by that. false = it cannot be used here.
static func use(state: PortState, data: String, whom: Array, n: int) -> bool:
	var t := PortBag.thing(data, n)
	if not can(state, data, n) or int(t.effect) == 0:
		return false
	for who: int in whom:
		_do(state, data, who, int(t.effect) & 0xfff, int(t["whole"]))
	if int(t.bits) & 0x40:
		PortBag.add(state, data, state.leads, n, -1)
		state.flags[USED] = 0                            # only for what is used up (MenuItemList_Finish)
	return true


## What it does to one person, outside of a fight.
static func _do(state: PortState, data: String, who: int, effect: int, value: int) -> void:
	var r := PortRecords.of(state, data, who)
	if not r:
		return
	var most := PortRecords.most_hp(r)
	if effect == 52:                                     # one of the four by chance that is not full yet; with all full a number is drawn, and one of the five does nothing
		var free := RAISES.keys().filter(func(k: int) -> bool: return int(r[RAISES[k]]) < 999)
		effect = free.pick_random() if free else 44 + randi() % 5
	match effect:
		22: r["hp"] = clampi(int(r["hp"]) + value, 0, most)
		23: r["hp"] = clampi(int(r["hp"]) + most * value / 100, 0, most)
		92:                                              # HP by percent, and points for the gauge, which is Jack's whoever of the party took it
			r["hp"] = clampi(int(r["hp"]) + most * value / 100, 0, most)
			var with := state.party.any(func(p: Array) -> bool: return p[0] == who)
			var of := PortRecords.of(state, data, 1 if with or who == 1 else who)
			of["volty"] = clampi(int(of.get("volty", 0)) + value, 0, 100)
		44, 46, 47, 48: r[RAISES[effect]] = clampi(int(r[RAISES[effect]]) + value, 0, 999)
		49: r["hp_most"] = clampi(int(r["hp_most"]) + value, 0, int(r["hp_limit"]))
		51:
			for k: String in RAISES.values():
				r[k] = clampi(int(r[k]) + value, 0, 999)
		86:
			if value & 255 < 50:
				state.flags[PortGoods.LEARNED + (value & 255)] = 1
		19: r["ailment"] = 0 if int(r.get("ailment", 0)) != DOWN else DOWN
	if effect >= 10 and effect <= 18 and int(r.get("ailment", 0)) == effect - 9:
		r["ailment"] = 0
	PortBonus.renew(state, data, who)                    # a blind one sees again


# ---- in a fight: what a thing would do, asked by the menu (whom_page.gd)

## {effect, value (ailments: strength, a number with a fraction), seconds, whom, all}. {} = it is of no use there.
static func in_fight(state: PortState, data: String, n: int) -> Dictionary:
	if not can(state, data, n, true):
		return {}
	var t := PortBag.thing(data, n)
	var effect := int(t.effect) & 0xfff
	return {effect = effect, value = float(t.value) if effect in range(1, 10) else int(t.whole), seconds = int(t.whole) / 60.0 if TIMED.has(effect) else 0.0, whom = _whom(t), all = _whom(t) in [4, 5]}


## All but the nectar help who still stands, the nectar only who is gone.
static func helps_in_fight(order: Dictionary, stands: bool) -> bool:
	return stands != (order.get("effect", 0) == 124)


## Percent that the Flee Ball works.
static func flees(level: int, highest_of_others: int) -> int:
	return 100 if level - highest_of_others >= 6 else 90
