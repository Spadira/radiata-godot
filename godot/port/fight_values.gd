class_name PortFightValues
## The numbers of one fighter: those he brings along and those worked out from them (Stats_FromEquipment, Stats_Compute).

var data: PortFightData  # where things and people come from
var record := {}                   # his own, changed by the fight
var creature := false              # has the short record: no things, but resistances of its own
var weapon := {}  # thing in his hands, {} = none
var armour := {}  # what he wears, {} = nothing
var attack := 0  # ATK with the weapon
var forged := 0                    # what a smith has added to the weapon (forge.gd)
var defence := 0  # DEF with armour, evasion and luck
var bare := false                  # Last Resort is at work: his defence is 0 whatever he wears (Stats_Defence)
var in_fight := false              # the numbers as pages show them while he fights: what the fight itself takes off, as blindness, is in bonus already
var resistance := 0                # against ailments
var extra := 0                     # is added to every hit
var ailing := 0                    # helps ailments of his own to take hold
var element := 0                   # of the blows, 0 = none
var element_worn := 0              # of what meets him
var sharp := 0                     # is added to the roll for critical hits
var bonus := {}                    # name -> added for a time, beside what the record says
var worn: Array = []  # numbers of the things
var size := 0.0                    # is added to the striking parts, by the size of the weapon
var resist := PackedByteArray()    # percent against ailments 1 to 10


## The numbers of person or creature `who`. worn: his things; own: his own record, which then is changed by the fight; without it he gets a copy of the disc's.
static func of(d: PortFightData, who: int, variant := 0, worn: Array = [], own := {}) -> PortFightValues:
	var v := PortFightValues.new()
	v.data = d
	v.creature = who >= 0x131
	v.record = own if own else d.record(who, variant).duplicate()      # his own goes on after the fight
	if v.record:
		v.dress([] if v.creature else worn)
	return v


## He wears these things: weapon, size, element and resistances come from them, then attack and defence.
func dress(what: Array) -> void:
	worn = what
	weapon = data.worn(worn, 1)
	armour = data.worn(worn, 2)
	size = [-20.0, 0.0, 20.0, 0.0][int(weapon["weapon"]["size"])] if weapon else 0.0
	element = int(weapon["weapon"]["element"]) if weapon else 0
	element_worn = int(armour["worn"]["element"]) if armour else int(record["element"])
	resist.resize(10)
	var all := [armour, data.worn(worn, 3), data.worn(worn, 3, 1)]
	for i in 10:                                         # the best counts, they are not added up
		var most := int(record["resist"][i]) if creature else 0
		for x: Dictionary in all:
			if x:
				most = maxi(most, int(x["worn"]["resist"][i]))
		resist[i] = most
	reckon()


## The smith's points on his weapon.
func forge(more: int) -> void:
	forged = more
	if more and record:
		reckon()


## One of atk, def, eva, luk with everything that is added to it, 0 to 999.
func with_bonus(name: String) -> int:
	return clampi(int(record[name]) + int(record[name + "_bonus"]) + int(bonus.get(name, 0)), 0, 999)


## Stats_Compute: attack, defence and what follows from evasion and luck. Whole numbers, cut off as in the original.
func reckon() -> void:
	var quick := with_bonus("eva")
	var luck := with_bonus("luk")
	attack = mini(with_bonus("atk") + (int(weapon["weapon"]["strength"]) + forged if weapon else 0), 999)
	defence = 0 if bare else mini(with_bonus("def") + (int(armour["worn"]["strength"]) if armour else 0) + quick / 2 + luck / 5, 999)
	resistance = quick / 10 + luck / 20
	extra = resistance
	ailing = luck / 8


## The most HP he can have now, never beyond the limit of his record.
func most_hp() -> int:
	return clampi(int(record["hp_most"]) + int(record["hp_bonus"]) + int(bonus.get("hp", 0)), 0, int(record["hp_limit"]))
