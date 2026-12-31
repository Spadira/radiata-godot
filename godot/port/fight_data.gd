class_name PortFightData
## What fights are made of, as tools/export_battle.py took it from the disc: people, creatures, things, attacks.
## Loaded once, at the first fight.

var folder := ""  # data/battle
var persons := {}  # number -> record
var creatures := {}  # number and variant -> record
var things := {}  # number -> thing
var _own := {}                     # records a fight may change by now: number -> true
var _attacks := {}                 # person -> records


## Reads everything from data/battle except the attacks, which come person by person.
func _init(data: String) -> void:
	folder = data.path_join("battle")
	persons = _read("persons.json").duplicate()          # a fight changes them: record() copies the one that is asked for
	creatures = _read("creatures.json").duplicate()
	things = _read("things.json")


## One of its files, kept for the next time.
func _read(name: String) -> Variant:
	return PortKnown.json(PortKnown.tried(folder.path_join(name)))


## Thing n, {} if there is none.
func thing(n: int) -> Dictionary:
	return things.get(str(n), {})


## Somebody's record: people below 131h have one of their own, all others one by number and variant; variant 0 when that one does not exist (Fighter_BodySetUp).
func record(who: int, variant := 0) -> Dictionary:
	var from := persons if who < 0x131 else creatures
	if from.has(str(who)) and not _own.has(who):
		_own[who] = true
		from[str(who)] = from[str(who)].duplicate(true)
	if who < 0x131:
		return persons.get(str(who), {})
	var all: Dictionary = creatures.get(str(who), {})
	return all.get(str(variant), all.get("0", {}))


## The nth of the things worn that is of this kind: 1 weapon, 2 armour, 3 accessory (Fighter_HasWorn).
func worn(what: Array, kind: int, n := 0) -> Dictionary:
	for x: int in what:
		var one := thing(x)
		if one and one["kind"] == kind:
			if n == 0:
				return one
			n -= 1
	return {}


## {motion: attack}, the combo and the times between attacks for somebody with this kind of figure and weapon (AttackSet_Load, Fighter_LoadAttacks).
## Later records add to earlier ones; one for everything counts only as long as none came that fits exactly.
func attacks(who: int, figure: int, weapon: Dictionary) -> Dictionary:
	if not _attacks.has(who):
		_attacks[who] = _read("attacks/%d.json" % who)
	var records: Array = _attacks[who] if _attacks[who] is Array else []
	var key := [0, figure - 1 if figure and figure % 2 == 0 else figure, int(weapon["weapon"]["sort"]) if weapon else 0]
	var found := {}
	var open := [true, true]
	for r: Dictionary in records:
		var of: Array = r["key"]
		if int(of[0]) != key[0] or not int(of[1]) in [0, key[1]] or not int(of[2]) in [0, key[2]]:
			continue
		var fits := true
		for i in 2:
			if int(of[i + 1]) == 0:
				if not open[i]:
					fits = false
					break
			else:
				open[i] = false
		if not fits:
			continue
		if r["attacks"]:
			found["attacks"] = r["attacks"]
		found["combo"] = r["combo"]
		if r.has("blend"):
			found["numbers"] = r["numbers"]
			found["blend"] = r["blend"]
	return found
