class_name PortMore
## Tables for the pages of the menu that came later: the order SELECT sorts things by, who stands where in a link, large pictures (tools/export_menu_more.py).

static var _all := {}  # data/scripts/menu_more.json, read once


## One group of the tables; empty ones when the file is not there.
static func _of(data: String, group: String) -> Variant:
	if not _all:
		var path := data.path_join("scripts/menu_more.json")
		var json: Variant = PortKnown.take(path) if FileAccess.file_exists(path) else null
		_all = json if json is Dictionary else {rank = [], places = {}, picture = {}}
	return _all[group]


## Puts all things of a person in order (ItemSort_Run). The original works out a different order for each tab and then does not use it: it is always this one.
static func sort(state: PortState, data: String, who: int) -> bool:
	var rank: Array = _of(data, "rank")
	var has: Dictionary = state.things.get(who, {})
	if not rank or not has:
		return false
	var all := has.keys()
	all.sort_custom(func(a: int, b: int) -> bool: return [rank[a] if a < rank.size() else INF, a] < [rank[b] if b < rank.size() else INF, b])
	var now := {}
	for n: int in all:
		now[n] = has[n]
	state.things[who] = now
	state.lies.erase(who)                                # equal pieces lie side by side again, in this order
	return true


## For each of the four of the party the place in this link, 0 to 3, -1 = none (MenuLinkShape_Load). What does not make sense counts as the order of the party.
static func places(state: PortState, data: String, link: int) -> Array:
	var how: Array = (_of(data, "places") as Dictionary).get(str(link), [])
	var out := how.map(func(f: Array) -> int: return state.flag(int(f[0]), int(f[1]) - 1)).map(func(n: int) -> int: return n if n < 4 else -1)
	var seen := {}
	for n: int in out:
		if n >= 0:
			if seen.has(n):
				return [0, 1, 2, 3]
			seen[n] = true
	return out if seen else [0, 1, 2, 3]


## Keeps the places of a link in the flags of the game, as `places` reads them.
static func store(state: PortState, data: String, link: int, all: Array) -> void:
	var how: Array = (_of(data, "places") as Dictionary).get(str(link), [])
	for i in how.size():
		state.set_flag(int(how[i][0]), int(how[i][1]) - 1, all[i] if all[i] >= 0 else 7)


## The large picture of a thing, "" = none.
static func picture_of(data: String, thing: int) -> String:
	var n := int((_of(data, "picture") as Dictionary).get(str(thing), 0))
	return data.path_join("flat/thing_%d.png" % n) if n else ""
