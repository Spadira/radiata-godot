class_name PortPersonValues
## What scripts ask of a person that stands neither in the record nor in the book of values:
## whether it is a woman, how many things are carried and which one lies where, and which clothes the figure wears.

const WOMEN := "friends/women.json"  # list of numbers, tools/export_women.py

static var _women := {}            # folder of the data -> {number: true}


## Value 38 (hex): 1 for a woman, 0 for all others and for every number that is no person (ActorValue_IsWoman).
static func woman(data: String, who: int) -> int:
	if not _women.has(data):
		_women[data] = {}
		var list: Variant = PortKnown.json(data.path_join(WOMEN))
		for n: float in list if list is Array else []:
			_women[data][int(n)] = true
		if not _women[data]:
			push_warning("%s is not there: run SETUP.cmd again. Nobody counts as a woman." % WOMEN)
	return int(_women[data].has(who))


## The things of somebody by the places they lie on: those of the story first, then all others (Person_CountStoryItems, Person_CountItems).
## A place is [thing, how many, in use].
static func places(state: PortState, data: String, who: int) -> Array:
	var all := PortBag.entries(state, data, who)
	return all.filter(func(e: Array) -> bool: return PortBag.important(data, e[0])) + all.filter(func(e: Array) -> bool: return not PortBag.important(data, e[0]))


## Value 2b (hex): how many places are taken in both lists; people only (ActorValue_ItemCount).
static func carried(state: PortState, data: String, who: int) -> int:
	return PortBag.places(state, data, who) + PortBag.places(state, data, who, true) if who > 0 and who < PortRecords.PEOPLE else 0


## The thing on place n of somebody, counted from 0; 0 = nothing lies there (Cmd19_Items, kind 2).
static func thing_at(state: PortState, data: String, who: int, n: int) -> int:
	var all := places(state, data, who)
	return int(all[n][0]) if n >= 0 and n < all.size() else 0


## Value 40 (hex): number of the clothes his figure has on, 1 = the first; 0 = he has no figure in this room (ActorValue_ModelKind).
static func clothes(one: PortPeople.One) -> int:
	if not one or not one.actor:
		return 0
	return one.wears if one.wears else one.has_on if one.has_on else maxi(one.clothes, 1)
