class_name PortGoods
## Buying and selling (Shop_FillList, Shop_Trade, Shop_PutOn). A shop sells what the shopkeeper carries: it has no list of its own.
## Nothing gets less by buying, and the shopkeeper gets no money. Prices: tools/export_trade.py.

const BUY := 8  # how the shop is used, as the script numbers it
const SELL := 9  # the other way round
const PHONOGRAPH := 260  # "person" in whose bag the records of the phonograph lie
const LEARNED := 0x3b6             # + number of a command: known, from a book
const NO_ROOM := 42                # texts of the shop
const NO_MONEY := 43  # and the one for too little money


## What thing n costs, in dagols, before anything off.
static func price(data: String, n: int) -> int:
	return int(PortBag.more(data).things.get(str(n), [0, 0, 0, 0])[0])


## What one gets for it.
static func gets(data: String, n: int) -> int:
	return int(PortBag.more(data).things.get(str(n), [0, 0, 0, 0])[1])


## The third number of a thing: the music of a record, the command a book teaches.
static func word(data: String, n: int) -> int:
	return int(PortBag.more(data).things.get(str(n), [0, 0, 0, 0])[2])


const QUICKENS := 2 << 12 | 57      # effect of a thing that lets whoever wears it walk faster
const MIDDLE := 2 << 12 | 116       # effect of a thing that holds whoever leads and wears it at the middle pace (Leprechaun)
static var _slow := {}             # folder -> the things that do so
static var _quick := {}            # folder -> {thing: percent}, only those that do


## By how many percent this person walks faster for what is worn (EffectOf_WalkSpeed_Start 002e8480).
static func quicker(state: PortState, data: String, who: int) -> int:
	if not _quick.has(data):
		var file := data.path_join("battle/things.json")
		if not Mods.content.exists(file):
			return 0
		var all: Variant = PortKnown.json(file)
		if not all is Dictionary:                        # missing or damaged: looked at again the next time
			PortKnown.discard_invalid(file)
			return 0
		var found := {}
		var slow := []
		for n: String in all:
			if not all[n] is Dictionary:
				PortKnown.discard_invalid(file)
				return 0
			if int(all[n].get("effect", 0)) == MIDDLE:
				slow.append(int(n))
			if int(all[n].get("effect", 0)) == QUICKENS:
				found[int(n)] = int(all[n].get("whole", 0))
		_slow[data] = slow
		_quick[data] = found
	var sum := 0
	for n in state.worn_by(who):
		sum += _quick[data].get(n, 0)
	return sum


## Does he wear something that holds him at the middle pace?
static func holds_back(state: PortState, data: String, who: int) -> bool:
	quicker(state, data, who)                            # reads the list
	return state.worn_by(who).any(func(n: int) -> bool: return n in _slow.get(data, []))


## Dagols of this person.
static func money(state: PortState, data: String, who: int) -> int:
	return PortRecords.value(state, data, who, 0x06)


## Is the record in the phonograph already, or the book's command learned?
static func _known(state: PortState, data: String, n: int) -> bool:
	match int(PortBag.thing(data, n).get("kind", 0)):
		5: return state.things.get(PHONOGRAPH, {}).has(n)
		6: return word(data, n) < 50 and state.flags[LEARNED + word(data, n)] != 0
	return false


## The lines of the list: {thing, price, many: how many one can buy or has to sell, own: how many the leader has, worn, known: the record or the book's command is there already}.
static func lines(state: PortState, data: String, how: int, seller: int, buyer: int, only := 0) -> Array:
	var out := []
	var seen := {}
	var rate := PortBonus.rate(state, data)
	var entries := PortBag.entries(state, data, seller)
	if how == BUY:
		entries = Mods.content.shop(seller, entries)
	for e: Array in entries:
		var n: int = e[0]
		var t := PortBag.thing(data, n)
		if not t:
			continue
		if how == BUY:
			if e[2] or seen.has(n) or only and only != int(t.kind) or PortBag.marked_at(state, data, seller, n, e[3]):
				continue
			seen[n] = true
			var cost := rate * price(data, n) / 100
			out.append({thing = n, price = cost, many = _most(state, data, buyer, n, cost), own = state.things.get(state.leads, {}).get(n, 0), worn = false, known = _known(state, data, n), place = e[3]})
		elif int(t.word) & 1:
			out.append({thing = n, price = gets(data, n), many = e[1], own = 0, worn = e[2], known = _known(state, data, n), place = e[3]})
	return out


## How many can be bought: as many as there is room and money for. Single things need a place each, of others a pile holds 99.
static func _most(state: PortState, data: String, buyer: int, n: int, cost: int) -> int:
	var most := mini(PortBag.PLACES - PortBag.places(state, data, buyer), PortBag.PILE) if PortBag.single(data, n) else PortBag.PILE - int(state.things.get(buyer, {}).get(n, 0))
	return maxi(mini(most, money(state, data, buyer) / cost) if cost else most, 0)


## Why it cannot be bought: 0 = it can, else a text of the shop. No money comes before no room, and is asked by the full price.
static func refuses(state: PortState, data: String, buyer: int, line: Dictionary) -> int:
	if line.many > 0 and PortBag.has_room(state, data, buyer, line.thing):
		return 0
	return NO_MONEY if price(data, line.thing) > money(state, data, buyer) else NO_ROOM


## true = weapon or clothes were bought that can be put on at once.
static func trade(state: PortState, data: String, how: int, seller: int, buyer: int, line: Dictionary, many: int) -> bool:
	var n: int = line.thing
	if how == BUY:
		PortRecords.set_value(state, data, buyer, 0x06, money(state, data, buyer) - int(line.price) * many)
		PortBag.add(state, data, buyer, n, many)
		var kind := int(PortBag.thing(data, n).kind)
		return kind == 2 or kind == 1 and buyer == 1
	PortRecords.set_value(state, data, seller, 0x06, money(state, data, seller) + int(line.price) * many)
	if PortBag.single(data, n):
		PortBag.take_piece(state, seller, n, line.worn, line.get("place", -1))
	else:
		PortBag.add(state, data, seller, n, -many)
	return false


## The bought weapon or clothes in place of the old ones; only Jack does it.
static func put_on(days: PortDays, who: int, n: int) -> void:
	if who != 1:
		return
	var data := days.people.data
	var kind := int(PortBag.thing(data, n).get("kind", 0))
	if not kind in [1, 2]:
		return
	var old := 0
	for x: int in days.state.worn_by(who):
		if not old and int(PortBag.thing(data, x).get("kind", 0)) == kind:
			old = x
	days.change(who, old, n)


# ---- shelf, phonograph, handing over (window 7, kinds 0 to 7)

## What the box shows of somebody's things: books to read, records, or what may be handed over.
static func box(state: PortState, data: String, how: int, from: int, only := 0) -> Array:
	return PortBag.entries(state, data, from).filter(func(e: Array) -> bool:
		var t := PortBag.thing(data, e[0])
		if e[2] or not t:
			return false
		match how:
			0, 1: return int(t.kind) == 4
			2, 3: return int(t.kind) == 4 and word(data, e[0]) & 1 == 1
			4, 5, 6: return int(t.kind) == 5
			7: return int(t.word) & 4 != 0 and (only == 0 or only == int(t.kind))
		return true)


## One piece from one bag into another; false = no room there, or nothing here that could go: then nothing has changed. The original takes it out first, and without room it is lost.
## Equipment: the piece chosen (place: the last word of its line), which is never a worn one (Box_MoveOne 00398610, Items_RemoveEntry 00292bc0).
## add() alone passes over a worn equal piece: nothing went out, one came in, and the thing was doubled.
static func move_one(state: PortState, data: String, from: int, to: int, n: int, place := -1) -> bool:
	if not PortBag.has_room(state, data, to, n) or not PortBag.takes(state, data, to, n):
		return false
	var single := PortBag.single(data, n)
	if single and int(state.things.get(from, {}).get(n, 0)) <= state.wears(from, n):
		return false
	if not (PortBag.take_piece(state, from, n, false, place) if single else PortBag.add(state, data, from, n, -1) > 0):
		return false
	return PortBag.add(state, data, to, n, 1) > 0
