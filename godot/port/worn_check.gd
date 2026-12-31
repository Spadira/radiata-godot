extends SceneTree
## What things worn do outside of fights (worn_deeds.gd): HP for the way with the Power Stone, the two names of person 45 by the hour and by her own plan, the flag of the Magic Mirror.
## Run: --headless -s port/worn_check.gd

const STONE := 634                 # Power Stone
const MIRROR := 649                # Magic Mirror
const STAFF := 234                 # Wellness, the weapon of person 45
const PLACES := 450                # group of flags: where the rare creature may lie
const WEARS := 24                  # Elwen, who can wear the stone; any other member would do

var wrong := 0                     # faults
var people: PortPeople
var state := PortState.new()


## The people have to be in the tree first.
func _init() -> void:
	_go.call_deferred()


## All tests, one after the other.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	people = PortPeople.new()
	root.add_child(people)
	people.open(data, Mods.new(data.path_join("../mods"), false), state)
	state.flags[0] = 0
	state.flags[0x63] = 0
	_way()
	_names()
	_plan()
	_mirror()
	_walk(data)
	print("worn_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Prints one line and counts it when it is not as it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var fits: bool = got == want
	wrong += int(not fits)
	print("%s %s: %s%s" % ["right" if fits else "WRONG", what, got, "" if fits else " in place of %s" % [want]])


## Gives somebody a thing and puts it on.
func _give(who: int, thing: int) -> void:
	PortBag.add(state, people.data, who, thing, 1)
	people.days.wear(who, 2, thing | 1 << 16)


## So many units for one HP.
func _way() -> void:
	state.party = [[1, true], [WEARS, false]]
	_give(WEARS, STONE)
	var r := PortRecords.of(state, people.data, WEARS)
	r["hp"] = 10
	var worn := PortWornDeeds.new()
	var walk := func(rounds: int, way: float) -> int:
		for i in rounds:
			worn.step(people, way)
		return r["hp"]
	tell("59 units", walk.call(59, 1.0), 10)
	tell("60 units", walk.call(1, 1.0), 11)
	tell("100 units in one round and 59 more: the surplus is lost", [walk.call(1, 100.0), walk.call(59, 1.0)], [12, 12])
	state.flags[0] = 1
	tell("in a scene", walk.call(100, 1.0), 12)
	state.flags[0] = 0
	tell("the way of the scene counts once", walk.call(1, 0.0), 13)
	r["hp"] = PortRecords.most_hp(r)
	tell("never more than he can have", walk.call(200, 1.0), PortRecords.most_hp(r))
	var other := 81                                      # something else he wears, before the stone in his pockets
	state.things[WEARS] = {other: 1, STONE: 1}
	state.lies.erase(WEARS)
	state.worn[WEARS] = {other: 1, STONE: 1}
	r["hp"] = 10
	worn = PortWornDeeds.new()
	walk.call(59, 1.0)
	PortBag.take_piece(state, WEARS, other, true)
	tell("another thing taken off after 59 units, then one more", walk.call(1, 1.0), 11)
	r["hp"] = 10
	state.party = [[1, true]]
	tell("not in the party", walk.call(200, 1.0), 10)


## Name, clothes, thing in use of person 45.
func _she() -> Array:
	var one: PortPeople.One = people.ones[PortWornDeeds.SHE]
	return [state.records[PortWornDeeds.SHE]["name"], people.names[str(PortPeople.file_of(PortWornDeeds.SHE))], PortMenu.name_of(people.data, PortWornDeeds.SHE), one.clothes, state.wears(PortWornDeeds.SHE, 0x17f), state.wears(PortWornDeeds.SHE, 0x223)]


## The hour changes who she is.
func _names() -> void:
	var she := PortWornDeeds.SHE
	PortRecords.of(state, people.data, she)
	for thing: int in [0x17f, 0x223]:
		PortBag.add(state, people.data, she, thing, 1)
	_give(she, STAFF)
	state.party = [[1, true], [she, false]]
	var worn := PortWornDeeds.new()
	var at := func(hour: int) -> Array:
		state.clock = hour * PortState.HOUR
		worn.step(people, 0.0)
		return _she()
	var by_day := ["Cornelia", "Cornelia", "Cornelia", 1, 1, 0]
	var by_night := ["Rachel", "Rachel", "Rachel", 3, 0, 1]
	tell("17 h", at.call(17), by_day)
	tell("18 h", at.call(18), by_night)
	tell("5 h", at.call(5), by_night)
	tell("6 h", at.call(6), by_day)
	state.flags[PortWornDeeds.FIGHTS] = 1
	tell("22 h in a fight", at.call(22), by_day)
	state.flags[PortWornDeeds.FIGHTS] = 0
	state.party = [[1, true]]
	tell("22 h and not in the party", at.call(22), by_day)


## Command d5 as her own plans have it.
func _plan() -> void:
	var r := PortScripts.Run.new()
	r.who = PortWornDeeds.SHE
	people.command(0xd5, 0, PackedInt64Array([0x2082, 2]), r)
	tell("her plan at 0:00", _she(), ["Rachel", "Rachel", "Rachel", 3, 0, 1])
	state.records[PortWornDeeds.SHE] = state.records[PortWornDeeds.SHE].duplicate()
	people.names[str(PortPeople.file_of(PortWornDeeds.SHE))] = "?"
	PortWornDeeds.call_her(people)
	tell("a game that is loaded by night", _she()[1], "Rachel")
	people.command(0xd5, 0, PackedInt64Array([0x2082, 1]), r)
	tell("her plan at 5:21", _she(), ["Cornelia", "Cornelia", "Cornelia", 1, 1, 0])


## The flag follows whoever wears it and is here.
func _mirror() -> void:
	var worn := func() -> int: return state.flags[PortWornDeeds.MIRROR_WORN]
	state.party = [[1, true]]
	_give(WEARS, MIRROR)
	tell("the mirror on somebody who is not here", worn.call(), 0)
	people.days.party(WEARS, 1, false)
	tell("he joins", worn.call(), 1)
	people.days.wear(WEARS, 2, MIRROR)
	tell("taken off", worn.call(), 0)
	people.days.wear(WEARS, 2, MIRROR | 1 << 16)
	tell("put on", worn.call(), 1)
	people.days.party(WEARS, 0, true)
	tell("he leaves", worn.call(), 0)
	var laid := []                                       # the script of the new day asks for the flag
	for on: int in [0, 1]:
		state.flags[PortWornDeeds.MIRROR_WORN] = on
		people.days.new_day()
		laid.append(people.days.ask(PLACES, 1))
	print("    places with rare creatures on a new day: %s" % [laid])
	tell("twice as many with the mirror", laid[0] > 0 and laid[1] == 2 * laid[0], true)


## A game in which he walks: the round of the field counts his way.
func _walk(data: String) -> void:
	var field := PortField.new()
	field.people.show_figures = false
	root.add_child(field)
	field.set_physics_process(false)                     # only in the tree: coming in gives it its own rounds back
	field.set_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.state.party = [[1, true], [WEARS, false]]
	PortBag.add(field.state, data, WEARS, STONE, 1)
	field.people.days.wear(WEARS, 2, STONE | 1 << 16)
	var r := PortRecords.of(field.state, data, WEARS)
	for i in 60:
		field._physics_process(1.0 / 60)
	r["hp"] = 1
	field.state.flags[0] = 0
	field.state.flags[PortWornDeeds.STANDS] = 0
	var gone := 0.0
	for i in 600:
		field.hand = Vector2(0, 1 if i / 60 % 2 else -1)
		var was := field.jack.at
		field._physics_process(1.0 / 60)
		gone += was.distance_to(field.jack.at)
	print("    he went %d units" % gone)
	tell("HP for his way in a room", gone > 300 and r["hp"] > 1 and r["hp"] <= 1 + int(gone / 60), true)
