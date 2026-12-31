class_name PortBonus
## What the things somebody wears and their ability add to attack, defence, evasion, luck and HP for as long as they last
## (EffectOf_StatPlus_Start, EffectOf_AllStats_Start, EffectOf_DayNight_Start). They all add up. In the original each is an effect
## that changes the record when it comes and when it goes; here the sums are worked out anew.

const OFF := 114                   # percent off in shops; only things worn, of the one who leads
const FROM_THINGS := 2             # the source an effect of a thing worn has
const NAMES := {25: "atk", 26: "atk", 31: "def", 28: "eva", 32: "luk", 113: "luk", 108: "hp"}  # effect -> value it adds a fixed number to
const SHARES := {27: "atk", 88: "def", 29: "eva"}      # percent of the own number
const FOUR := ["atk", "def", "eva", "luk"]  # the four values an effect for all of them raises
const DAY := 35                    # by day, the next one by night
const ALL := 129  # raises all four, and HP
const MORNING := 6  # hour at which the day begins for effect 35
const BLIND := 8                   # ailment
const NOTHING_LEFT := 9990         # it takes so much off evasion and luck, so that both count as 0
const EVENING := 18  # hour at which it ends


## [effect, value] of everything they wear, and of the ability.
static func effects(data: String, worn: Array, ability := 0, level := 0) -> Array:
	var out := []
	for n: int in worn:
		var t := PortBag.thing(data, n)
		var e := int(t.get("effect", 0))
		if e >> 12 == FROM_THINGS:
			out.append([e & 0xfff, int(t["whole"])])
	var of: Array = PortBag.more(data).abilities.get(str(ability), [])
	if of and level > 0:
		out.append([int(of[0]), int(of[mini(level, 5)])])
	return out


## What all these effects add up to: {atk, def, eva, luk, hp}. record: own numbers, for those that give percent of them; all: [effect, value] each; clock: time in rounds, some count only by day or by night.
static func sums(record: Dictionary, all: Array, clock: int) -> Dictionary:
	var out := {atk = 0, def = 0, eva = 0, luk = 0, hp = 0}
	var hour := clock % PortState.DAY / PortState.HOUR
	var by_day := hour >= MORNING and hour < EVENING
	for e: Array in all:
		var kind: int = e[0]
		var by: int = e[1]
		if NAMES.has(kind):
			out[NAMES[kind]] += by
		elif SHARES.has(kind):
			out[SHARES[kind]] += by * int(record.get(SHARES[kind], 0)) / 100
		elif kind == ALL or kind == DAY and by_day or kind == DAY + 1 and not by_day:
			for k: String in FOUR:
				out[k] += by
			if kind == ALL:
				out.hp += by
	return out


## Into a record: the bonus beside each number. When the most HP sink, the HP sink with them. Who is blind has neither evasion nor luck until he is cured (EffectOf_Ailment_Start);
## not so with fighting, since the effects of a fight take that off themselves (effects.gd).
static func into(record: Dictionary, data: String, worn: Array, clock: int, fighting := false) -> void:
	if not record.has("atk"):
		return
	var by := sums(record, effects(data, worn, int(record.get("ability", 0)), int(record.get("ability_level", 0))), clock)
	for k: String in by:
		record[k + "_bonus"] = by[k]
	if int(record.get("ailment", 0)) == BLIND and not fighting:
		record["eva_bonus"] -= NOTHING_LEFT
		record["luk_bonus"] -= NOTHING_LEFT
	record["hp"] = clampi(int(record["hp"]), 0, PortRecords.most_hp(record))


## After something was put on, taken off or learned, after a cure, and before and after a fight. Only the leader and the party have it all the time (Party_Join, Party_Remove);
## others for a fight (Effect_AddAll).
static func renew(state: PortState, data: String, who: int, fighting := false) -> void:
	PortWornDeeds.tell_mirror(state, data)
	if state.records.has(who):
		var r: Dictionary = state.records[who]
		if fighting or who in [1, state.leads] or state.party.any(func(p: Array) -> bool: return p[0] == who):
			into(r, data, state.worn_by(who), state.clock, fighting or state.flags[PortState.FIGHT_ON] != 0)      # also when the menu of a fight changes something: blindness is taken off once only
		elif r.has("atk"):
			for k: String in NAMES.values():
				r[k + "_bonus"] = 0
			r["hp"] = mini(int(r["hp"]), PortRecords.most_hp(r))


## Percent of the price that is left, for things in shops (Shop_FillList).
static func rate(state: PortState, data: String) -> int:
	var left := 100
	for e: Array in effects(data, state.worn_by(state.leads)):
		if e[0] == OFF:
			left -= e[1]
	return left
