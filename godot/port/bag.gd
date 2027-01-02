class_name PortBag
## What people carry, by the rules of the original (Items_Add, Items_Find): 100 places, ten more for the important things of the story.
## Weapons, clothes and ornaments take a place each; of all else up to 99 lie on one place.

const PLACES := 100  # for all that is not important
const IMPORTANT := 10  # further places, only for the things of the story
const PILE := 99  # most that lie on one place

static var _trade_root := ""
static var _more := {}  # what data/scripts/trade.json holds, read once


## Prices, books, abilities and links (tools/export_trade.py).
static func more(data: String) -> Dictionary:
	if data != _trade_root or not _more:
		_trade_root = data
		var path := data.path_join("scripts/trade.json")
		var all: Variant = PortKnown.json(path) if FileAccess.file_exists(path) else null
		_more = all if all is Dictionary else {things = {}, abilities = {}, about = {}, points = {}, links = {}, whom = {}, books = {}, said = {}, shop = []}
	return _more


## The entry of thing n: name, kind, bits, picture; {} if there is none.
static func thing(data: String, n: int) -> Dictionary:
	return PortMenu.things_of(data).thing(n)


## A place of its own for each piece?
static func single(data: String, n: int) -> bool:
	return int(thing(data, n).get("word", 0)) & 16 != 0


## Belongs to the story: it cannot be sold or thrown away and has places of its own (bit 0).
static func important(data: String, n: int) -> bool:
	return int(thing(data, n).get("bits", 0)) & 1 != 0


## The places of a person one after the other as the original has them, each with the number of its thing: first those for the story, then the others.
## Every piece lies where it was put, at the first free place (Items_Add). `things` only counts; what it holds and `lies` does not know, as in an older saved game, comes behind in the order of `things`.
static func lying(state: PortState, data: String, who: int) -> Array:
	var has: Dictionary = state.things.get(who, {})
	var left := {}                                       # thing -> places it still needs
	for n: int in has:
		left[n] = int(has[n]) if single(data, n) else 1
	var story := []
	var others := []
	var put := func(n: int) -> void:
		(story if important(data, n) else others).append(n)
		left[n] -= 1
	for n: Variant in state.lies.get(who, []):
		if n is int and left.get(n, 0) > 0:
			put.call(n)
	for n: int in has:
		while left[n] > 0:
			put.call(n)
	return story + others


## Marks and wear belong to an occurrence of the item, not every copy of it.
## Saves before 0.55 store true for the first marked entry (Cmd19_Items).
static func marked(state: PortState, who: int, n: int) -> Array:
	var value: Variant = state.marks.get(who, {}).get(n, false)
	return value if value is Array else [0] if value else []


static func marked_at(state: PortState, data: String, who: int, n: int, place: int) -> bool:
	if place < 0 or not state.marks.get(who, {}).has(n):
		return false
	return lying(state, data, who).slice(0, place).count(n) in marked(state, who, n)


static func wearing(state: PortState, who: int, n: int) -> Array:
	var count := state.wears(who, n)
	var slots: Variant = state.worn_slots.get(who, {}).get(n, [])
	return slots if slots is Array and slots.size() == count else range(count)


static func _positions(table: Dictionary, who: int, n: int, slots: Array) -> void:
	if slots.is_empty():
		table.get(who, {}).erase(n)
	else:
		table.get_or_add(who, {})[n] = slots


static func _shift(slots: Array, removed: int, inserted := -1) -> Array:
	var result := []
	for i: int in slots:
		if i != removed:
			var j := i - int(i > removed)
			result.append(j + int(inserted >= 0 and j >= inserted))
		elif inserted >= 0:
			result.append(inserted)
	return result


static func _leaves(state: PortState, who: int, n: int, in_use: bool, place := -1) -> bool:
	var all: Array = state.lies.get(who, [])
	var worn := wearing(state, who, n)
	var ordinal := 0
	for i in all.size():
		if all[i] != n:
			continue
		if (place < 0 or i == place) and (ordinal in worn) == in_use:
			_positions(state.marks, who, n, _shift(marked(state, who, n), ordinal))
			_positions(state.worn_slots, who, n, _shift(worn, ordinal))
			all.remove_at(i)
			return true
		ordinal += 1
	return false


## What was put in last of thing n goes to this place, and what lies there moves back (Items_Replace, once the old piece is out).
static func put_at(state: PortState, who: int, n: int, place: int) -> void:
	var all: Array = state.lies.get(who, [])
	var from := all.rfind(n)
	if from >= 0 and place >= 0 and place < all.size():
		var last := all.count(n) - 1
		if last > 0:
			var dest := all.slice(0, place).count(n)
			_positions(state.marks, who, n, _shift(marked(state, who, n), last, dest))
			_positions(state.worn_slots, who, n, _shift(wearing(state, who, n), last, dest))
		all.remove_at(from)
		all.insert(place, n)


## How many places are taken.
static func places(state: PortState, data: String, who: int, of_story := false) -> int:
	var sum := 0
	var has: Dictionary = state.things.get(who, {})
	for n: int in has:
		if important(data, n) == of_story:
			sum += int(has[n]) if single(data, n) else 1
	return sum


## May they take one more? (Box_HasRoom, Shop_HasRoom). Only a thing that is one, and only somebody with a record. The hundred places are asked even for a thing of the story, which will not lie there;
## whether it finds one of its own ten is only seen when it is put in.
static func has_room(state: PortState, data: String, who: int, n: int) -> bool:
	var have: int = state.things.get(who, {}).get(n, 0)
	return n > 0 and who >= 0 and who < PortRecords.PEOPLE and have < PILE and (have and not single(data, n) or places(state, data, who) < PLACES)


## Would one more really find a place, in the ten for the story or the hundred for the rest? (Items_Add)
static func takes(state: PortState, data: String, who: int, n: int) -> bool:
	var have: int = state.things.get(who, {}).get(n, 0)
	return is_thing(data, n) and (have < PILE if have and not single(data, n) else places(state, data, who, important(data, n)) < (IMPORTANT if important(data, n) else PLACES))


## Kind 0 is no thing: nobody can have one.
static func is_thing(data: String, n: int) -> bool:
	return int(thing(data, n).get("kind", 0)) != 0


## Puts in, or with a number below 0 takes out. The answer is how many it really were.
## Of single things those in use are passed over, and each passed one counts as a try, as in the original. What is no thing cannot be put in.
static func add(state: PortState, data: String, who: int, n: int, many: int) -> int:
	var has: Dictionary = state.things.get_or_add(who, {})
	var have: int = has.get(n, 0)
	var moved := 0
	if many > 0 and not is_thing(data, n):
		return 0
	state.lies[who] = lying(state, data, who)
	if many > 0:
		var free := (IMPORTANT if important(data, n) else PLACES) - places(state, data, who, important(data, n))
		moved = clampi(free, 0, many) if single(data, n) else mini(many, PILE - have) if have or free > 0 else 0
		if moved > 0:
			has[n] = have + moved
	elif single(data, n):
		var worn := wearing(state, who, n)
		for i in mini(-many, have):
			moved += int(i not in worn)
	else:
		moved = mini(-many, have)
	if many < 0 and moved:
		has[n] = have - moved
		for i in moved if single(data, n) else 0:
			_leaves(state, who, n, false)
	if has.get(n, 0) == 0:
		_forget(state, who, n)
	state.lies[who] = lying(state, data, who)
	return moved


## One piece out, whether it is in use or not (Items_RemoveEntry). place: the last word of its line in `entries`, -1 = the first such piece. false = there is none.
static func take_piece(state: PortState, who: int, n: int, in_use: bool, place := -1) -> bool:
	var has: Dictionary = state.things.get(who, {})
	if int(has.get(n, 0)) <= 0:
		return false
	if not state.lies.has(who) and (state.marks.get(who, {}).has(n) or state.worn_slots.get(who, {}).has(n)):
		# A legacy save may contain only counts. For an individually selected item the occurrence is still known.
		var index := 0
		var worn := wearing(state, who, n)
		while index < int(has[n]) and (index in worn) != in_use:
			index += 1
		if index == int(has[n]):
			return false
		_positions(state.marks, who, n, _shift(marked(state, who, n), index))
		_positions(state.worn_slots, who, n, _shift(worn, index))
	if state.lies.get(who, []).count(n) >= int(has[n]):  # of a pile the place stays until the last is gone
		if not _leaves(state, who, n, in_use, place):
			return false
	has[n] = int(has[n]) - 1
	if in_use:
		var on: Dictionary = state.worn.get(who, {})
		if state.wears(who, n) <= 1:
			on.erase(n)
		else:
			on[n] -= 1
	if has[n] <= 0:
		_forget(state, who, n)
	return true


## The last piece is gone: nothing about this thing is noted any more, neither how many, nor its mark, nor that it is worn.
static func _forget(state: PortState, who: int, n: int) -> void:
	state.things.get(who, {}).erase(n)
	while n in state.lies.get(who, []):
		state.lies[who].erase(n)
	state.marks.get(who, {}).erase(n)
	state.worn.get(who, {}).erase(n)
	state.worn_slots.get(who, {}).erase(n)


## One more or one less of these in use.
static func put_on(state: PortState, who: int, n: int, by: int) -> void:
	var on: Dictionary = state.worn.get_or_add(who, {})
	var now := clampi(state.wears(who, n) + by, 0, int(state.things.get(who, {}).get(n, 0)))
	var slots := wearing(state, who, n).duplicate()
	while slots.size() > now:
		slots.pop_back()
	for i in now:
		if slots.size() < now and i not in slots:
			slots.append(i)
	_positions(state.worn_slots, who, n, slots)
	if now:
		on[n] = now
	else:
		on.erase(n)


## A line for each place, as lists show it: [thing, how many, in use, which place].
static func entries(state: PortState, data: String, who: int) -> Array:
	var out := []
	var has: Dictionary = state.things.get(who, {})
	var seen := {}                                       # thing -> pieces of it so far
	for n: int in lying(state, data, who):
		out.append([n, 1 if single(data, n) else int(has[n]), seen.get(n, 0) in wearing(state, who, n), out.size()])
		seen[n] = seen.get(n, 0) + 1
	return out
