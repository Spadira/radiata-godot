class_name PortBag
## What people carry, by the rules of the original (Items_Add, Items_Find): 100 places, ten more for the important things of the story.
## Weapons, clothes and ornaments take a place each; of all else up to 99 lie on one place.

const PLACES := 100  # for all that is not important
const IMPORTANT := 10  # further places, only for the things of the story
const PILE := 99  # most that lie on one place

static var _more := {}  # what data/scripts/trade.json holds, read once


## Prices, books, abilities and links (tools/export_trade.py).
static func more(data: String) -> Dictionary:
	if not _more:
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


## The piece at this place of `lying` goes, and those behind it move up. place -1: the first piece of thing n, or the first that is not in use.
## Of equal pieces those in use are the first ones.
static func _leaves(state: PortState, who: int, n: int, in_use: bool, place := -1) -> void:
	if not state.lies.has(who):
		return
	var all: Array = state.lies[who]
	if place < 0 or place >= all.size() or all[place] != n:
		place = all.find(n)
		for i in 0 if in_use else state.wears(who, n):
			place = all.find(n, place + 1) if place >= 0 else -1
	if place >= 0:
		all.remove_at(place)


## What was put in last of thing n goes to this place, and what lies there moves back (Items_Replace, once the old piece is out).
static func put_at(state: PortState, who: int, n: int, place: int) -> void:
	var all: Array = state.lies.get(who, [])
	var from := all.rfind(n)
	if from >= 0 and place >= 0 and place < all.size():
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
		var on := state.wears(who, n)
		moved = clampi(-many - on, 0, have - on)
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
	if state.lies.get(who, []).count(n) >= int(has[n]):  # of a pile the place stays until the last is gone
		_leaves(state, who, n, in_use, place)
	has[n] = int(has[n]) - 1
	if in_use:
		put_on(state, who, n, -1)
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


## One more or one less of these in use.
static func put_on(state: PortState, who: int, n: int, by: int) -> void:
	var on: Dictionary = state.worn.get_or_add(who, {})
	var now := clampi(state.wears(who, n) + by, 0, int(state.things.get(who, {}).get(n, 0)))
	if now:
		on[n] = now
	else:
		on.erase(n)


## A line for each place, as lists show it: [thing, how many, in use, which place]. Of equal pieces those in use are the first ones.
static func entries(state: PortState, data: String, who: int) -> Array:
	var out := []
	var has: Dictionary = state.things.get(who, {})
	var seen := {}                                       # thing -> pieces of it so far
	for n: int in lying(state, data, who):
		out.append([n, 1 if single(data, n) else int(has[n]), seen.get(n, 0) < state.wears(who, n), out.size()])
		seen[n] = seen.get(n, 0) + 1
	return out
