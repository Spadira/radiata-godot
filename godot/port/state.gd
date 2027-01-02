class_name PortState
extends RefCounted
## What the game remembers: flags, variables and the clock. A new game has everything at 0; then scene 800 hands out.

const HOUR := 216000               # the clock counts 60 for a second of the game's day
const DAY := 24 * HOUR  # 24 hours
const COMBOS := [[0x92, 0x96, 0x9a, 0x9e, 0xa2], [0xa6, 0xaa, 0xae, 0xb2, 0xb6], [0xba, 0xbe, 0xc2, 0xc6, 0xca], [0xce, 0xde, 0xe2, 0xe6, 0xea]]      # table 372680: the first of four flags
const ROUND := 60                  # a real second is a minute there

var mod_quests := {}  # stable quest id -> accepted or finished, retained while disabled
var flags := PackedByteArray()     # 8192
var vars := PackedInt32Array()     # 256 that are saved; 0 is the next number by chance
var previous_plans := {}            # person -> plan before the last People_NewDay (Cond_DayPlan)
var clock := 12 * HOUR             # with the days
var clock_stands := false  # no time passes
var waits := false                 # nor while somebody answers Jack, or a night goes by (Calendar_Runs)
var rounds := 0                    # played so far, 60 to a second
var party: Array = []              # [person, must stay], five at most; a third number: he stands on a later place than his turn here, for one before him is empty
var leads := 1  # person who is led in the field
var marked := 1                    # who of the party has the sign on the card in the menu and leads its side in a fight; one of the first four or nobody
var things := {}                   # person -> thing -> how many
var lies := {}                     # person -> the things in their pockets place by place, a single one once for each piece (bag.gd); who is missing has them in the order of `things`
var worn := {}                     # person -> thing -> how many of it are in use
var marks := {}                    # person -> item -> true (first entry, legacy saves) or marked occurrence numbers
var worn_slots := {}               # optional zero-based occurrence numbers of worn copies
var records := {}                  # person -> HP, level, experience, money and so on (records.gd)
var after := [0, 0]                # scene and script behind the fight that runs
var chosen := {}                   # person -> attacks, support and ability the player has chosen for a companion (companion.gd)
var lent := {}                     # person -> thing -> how many ornaments of the leader he has on loan


## A number by chance for variable 0, never 0: that marks a saved game in which it was not kept yet.
static func draw() -> int:
	return maxi(randi() & 0x7fffffff, 1)


## A new game: everything 0, but for the next number by chance.
func _init() -> void:
	flags.resize(8192)
	vars.resize(256)
	vars[0] = draw()


## Jack's combo with this kind of weapon, 1 to 4: five attacks, -1 = none (AttackSet_JackComboFromFlags).
func combo(weapon: int) -> Array:
	return COMBOS[weapon - 1].map(func(n: int) -> int: return -1 if flag(n, 3) == 15 else flag(n, 3)) if weapon in [1, 2, 3, 4] else []


## Time of the day in rounds of the clock.
func second() -> int:
	return clock % DAY


## A number out of more + 1 flags from n on, the first is the lowest bit. Numbers there is no flag for are off (Game_GetFlag 00276fc0).
func flag(n: int, more := 0) -> int:
	var out := 0
	for i in more + 1:
		if n + i >= 0 and n + i < flags.size() and flags[n + i]:
			out |= 1 << i
	return out


## Writes a number into more + 1 flags; those there are not are passed over.
func set_flag(n: int, more: int, value: int) -> void:
	for i in more + 1:
		if n + i >= 0 and n + i < flags.size():
			flags[n + i] = value >> i & 1


## What somebody has in use, in the order they have it; two equal things stand there twice.
func worn_by(who: int) -> Array:
	var out := []
	for n: int in things.get(who, {}):
		for i in wears(who, n):
			out.append(n)
	return out


## How many of this thing are in use.
func wears(who: int, n: int) -> int:
	return int(worn.get(who, {}).get(n, 0))


const FIGHT_ON := 0xdc             # flag: a fight is on
const LONGEST := 1000 * HOUR - 60  # the time played stays at 999:59:59
const LATEST := DAY - 3600         # 23:59: here the clock waits for the night

## One round. In a scene, and with flag 63, the clock stands. true = it is a minute to midnight, where it is held, and nothing keeps the night from beginning (Field_Walk).
func step() -> bool:
	if not clock_stands and not waits and not flags[0] and not flags[0x63]:
		clock += roundi(ROUND * Mods.content.rules.clock)
	if second() < LATEST:
		return false
	clock -= second() - LATEST
	return not flags[0] and not flags[0x63]


## Command 12: sixtieths, seconds, minutes, hours and the day; all ones = as it is. Nothing is carried over: 25 hours are 1, day 365 is 0 (Calendar_Set 00277840).
func set_clock(w: int, same_day: bool) -> void:
	var parts := [clock % 60, clock / 60 % 60, clock / 3600 % 60, clock / HOUR % 24, clock / DAY]
	var at := 0
	for i in 5:
		var full: int = [63, 63, 63, 31, 511][i]
		var x := w >> at & full
		at += [6, 6, 6, 5, 9][i]
		if x != full and not (i == 4 and same_day):
			parts[i] = x % [60, 60, 60, 24, 365][i]
	clock = parts[0] + 60 * (parts[1] + 60 * (parts[2] + 60 * (parts[3] + 24 * parts[4])))


## The time of the day for people, "07:30".
func hour_text() -> String:
	return "%02d:%02d" % [second() / HOUR, second() % HOUR / 3600]


## On which of the five places of the party number i of the list stands, from 0.
func place_of(i: int) -> int:
	return party[i][2] if party[i].size() > 2 else i


## Those on the first four places: only they are shown, earn and are asked to make room.
func first_four() -> Array:
	var out := []
	for i in party.size():
		if place_of(i) < 4:
			out.append(party[i])
	return out


## Somebody joins on the first free place (Party_Join).
func join(who: int, stays: bool) -> void:
	var at := 0
	while at < party.size() and place_of(at) == at:
		at += 1
	party.insert(at, [who, stays])
	_tidy()


## Number i of the list leaves, and the others move up (Party_Remove).
func part(i: int) -> void:
	party.remove_at(i)
	for k in range(i, party.size()):
		if party[k].size() > 2:
			party[k][2] -= 1
	_tidy()


## Whoever stands where his turn in the list says needs no place of his own.
func _tidy() -> void:
	for k in party.size():
		if party[k].size() > 2 and party[k][2] <= k:
			party[k].resize(2)
