class_name PortRecords
## What everybody is and has become: HP, level, experience, money, ability. A person's own record is made when somebody first asks for it
## and lies in state.records, whole numbers and a name only, so that it can be saved.
## Level_GiveExperience, Level_Queue and the ActorValue functions of the game.

const PEOPLE := 0x131              # from this number on they are creatures and have no record of their own
const MOST_LEVEL := 99  # nobody gets beyond
const MOST_EXPERIENCE := 9999999  # nor beyond this
const MOST_MONEY := 99999999  # dagols
const GROWS := ["hp_most", "atk", "def", "eva", "luk"]  # what a level adds to
const NUMBERS := [0, 1, 2, 3, 6, 7, 9, 0xc, 0xd, 0x14, 0x16, 0x17, 0x3f, 0x43, 0x44, 0x48]      # what scripts can ask of a record

static var _records_root := ""
static var _kinds_root := ""
static var _start := {}            # as on the disc
static var _more := {}  # battle/rewards.json: curves of experience, what each level adds
static var _kinds := {}            # thing -> 1 weapon, 2 armour


## Reads the tables of levels and rewards once.
static func more(folder: String) -> Dictionary:
	if folder != _records_root or not _more:
		_records_root = folder
		_start = _read(folder, "persons.json")
		_more = _read(folder, "rewards.json")
	return _more


## One file of data/battle, {} if it is not there.
static func _read(folder: String, name: String) -> Dictionary:
	var path := folder.path_join("battle").path_join(name)
	if not Mods.content.exists(path):
		return {}
	# Keep independent tables for mutable records while applying the mounted layers.
	var table: Variant = Mods.content.read(path)
	return table if table is Dictionary else {}


## {} for creatures and those the game has no record of.
static func of(state: PortState, folder: String, who: int) -> Dictionary:
	if state.records.has(who):
		return state.records[who]
	var also: Dictionary = more(folder).get("people", {}).get(str(who), {})
	var first: Dictionary = _start.get(str(who), {})
	if who <= 0 or who >= PEOPLE or not first:
		return {}
	var r := {}
	for from: Dictionary in [first, also]:
		for k: String in from:
			if from[k] is float:
				r[k] = int(from[k])
	r["name"] = first.get("name", "")
	state.records[who] = r
	PortBonus.renew(state, folder, who)
	return r


## What a level needs, for somebody of this curve.
static func needs(folder: String, curve: int, level: int) -> int:
	var all: Array = more(folder).get("curves", [])
	return int(all[curve][level - 1]) if curve >= 0 and curve < all.size() and level >= 1 and level <= MOST_LEVEL and level <= all[curve].size() else MOST_EXPERIENCE + 1


## Adds experience. The answer: one entry for each level that was reached, {level, hp_most, atk, def, eva, luk} as they are then.
static func give(state: PortState, folder: String, who: int, amount: int) -> Array:
	var r := of(state, folder, who)
	var steps := []
	if not r or amount <= 0:
		return steps
	r["experience"] = mini(int(r["experience"]) + amount, MOST_EXPERIENCE)
	var growth: Array = more(folder)["growth"].get(str(who), [])
	while int(r["level"]) < MOST_LEVEL and needs(folder, int(r["curve"]), int(r["level"]) + 1) <= int(r["experience"]):
		r["level"] += 1
		for i in GROWS.size():
			var by := int(growth[(int(r["level"]) - 1) * 5 + i]) if growth else 0
			r[GROWS[i]] = clampi(int(r[GROWS[i]]) + by, 0, int(r["hp_limit"]) if i == 0 else 999)
		steps.append(_now(r))
	return steps


## The numbers a level changes, as they are.
static func _now(r: Dictionary) -> Dictionary:
	var out := {level = r["level"]}
	for k: String in GROWS:
		out[k] = r[k]
	return out


## HP with the bonus, never beyond the limit of the record.
static func most_hp(r: Dictionary) -> int:
	return clampi(int(r["hp_most"]) + int(r["hp_bonus"]), 0, int(r["hp_limit"]))


## Changes how much somebody likes Jack, -1000 to 1000.
static func like(state: PortState, folder: String, who: int, by: int) -> void:
	var r := of(state, folder, who)
	if r:
		r["affection"] = clampi(int(r["affection"]) + by, -1000, 1000)


## For scripts; people only, all others answer 0.
static func value(state: PortState, folder: String, who: int, which: int) -> int:
	if which in [0x16, 0x17]:
		return _wears(state, folder, who, which - 0x15)
	var r := of(state, folder, who)
	if not r:
		return 0
	match which:
		0: return r["hp"]
		1: return most_hp(r)
		2: return r["hp_limit"]
		3: return clampi(int(r["eva"]) + int(r["eva_bonus"]), 0, 999)
		6: return r["money"]
		7: return clampi(int(r["luk"]) + int(r["luk_bonus"]), 0, 999)
		9: return r["affection"]
		0xc: return r["ailment"]
		0xd: return r["friend"]
		0x14: return r["group"]
		0x3f: return clampi(int(r.get("volty", 0)), 0, PortVolty.FULL)
		0x43: return r["level"]
		0x44: return r["experience"]
		0x48: return r["won_over"]
	return 0


## The other way round: scripts set a value, within its limits. 44 gives or takes experience, with the levels it brings.
static func set_value(state: PortState, folder: String, who: int, which: int, x: int) -> void:
	var r := of(state, folder, who)
	if not r:
		return
	match which:
		0: r["hp"] = clampi(x, 0, most_hp(r))
		1:
			r["hp_most"] = clampi(x, 0, int(r["hp_limit"]))
			if x < 0:                                    # ActorValue_MaxHp only adjusts current HP on a negative write
				r["hp"] = clampi(int(r["hp"]), 0, most_hp(r))
		2:
			r["hp_limit"] = maxi(x, 0)
			r["hp_most"] = mini(int(r["hp_most"]), int(r["hp_limit"]))
			if x < 0:
				r["hp"] = 0
		3: r["eva"] = clampi(x, 0, 999)
		6: r["money"] = clampi(x, 0, MOST_MONEY)
		7: r["luk"] = clampi(x, 0, 999)
		9: r["affection"] = clampi(x, -1000, 1000)
		0xd: r["friend"] = x & 1
		0x14 when x <= 16: r["group"] = x & 255
		0x3f: r["volty"] = clampi(x, 0, PortVolty.FULL)      # the next fight begins with it (ActorValue_VoltyPercent)
		0x44: give(state, folder, who, x - int(r["experience"]))
		0x48: r["won_over"] = x & 3


## The thing of this kind he wears: 1 weapon, 2 armour; 0 = none.
static func _wears(state: PortState, folder: String, who: int, kind: int) -> int:
	if folder != _kinds_root or not _kinds:
		_kinds_root = folder
		_kinds = {}
		var all := _read(folder, "things.json")
		for n: String in all:
			_kinds[int(n)] = int(all[n]["kind"])
	for n: int in state.worn_by(who):
		if _kinds.get(n, 0) == kind:
			return n
	return 0
