class_name PortAhead
extends RefCounted
## Looks what will be needed soon and has it read by other threads (stock.gd): the room behind a door, whoever is there, the figures of a fight.

const BRINGS := 0x20               # the command of scripts that brings somebody
const EACH_ROUND := 2              # orders carried out in one round
const AGAINST := 0x17              # and the one that names an opponent
const ROOM_OF := 0xc1              # and the one with which a plan says in which room somebody is
const TABLES := ["battle/held.json", "battle/persons.json", "battle/creatures.json", "battle/things.json", "battle/sets.json", "battle/missiles.json"]      # what _fighter looks things up in
const PARTY_AGAIN := 60            # rounds until the party is looked at once more

const NEARLY_FULL := 60            # points of the volty gauge from which on the film of the attack is read
const APART := 12                  # rounds between two orders for films: from 60 to 100 points a fight takes far longer than all of them
const SOON := 10 * PortPeople.MINUTE  # how early people of the next part of the day are read: ten minutes of the game

var _door := ""  # room behind the door that was looked at last
var _ordered := -1  # room a script has ordered, looked at last
var _foes := 0  # how many opponents of the coming fight have been seen to
var _fight := {}  # the description of that fight, to notice a new one
var _told := {}  # person -> end of the part of the day he was read for: once is enough, also if he had to make room again since
var _whom := 0  # whose turn it is in _soon
static var _fights_ready := false   # what every fight needs is put together
var _filmed := {}  # fighter of the running fight -> what his volty attack shows is ordered
var _wants: Array[Callable] = []   # what else is still to be ordered, a few each round: asking the disc for fifty files in one round is seen. true = not yet, once more later
var _orders: Array[Callable] = []  # what is still to be read for films, one after the other
var _order_in := 0  # rounds until the next of them
var _scenes := PortSceneAhead.new()        # scenes that may come next
var _stage := PortStageAhead.new()         # and whom and what they bring
var _worn := PortWornAhead.new()           # what people put on by their scripts
var _place := ""  # room of the fight that may come
var _here := -1  # room whose creatures were looked at
var _beasts := {}  # [creature, behaviour] -> true: whom its scripts name is read
var _party_in := 0  # rounds until the party is looked at again


## Once a round.
func step(field: PortField) -> void:
	var door: String = field._way[0] if field._goes_in else field._next[0] if field._next else ""      # on his way through, or before one; a map or a warp has no door to stand before
	if door != _door:
		_door = door
		if door:
			_room(field, door)
			_wants.append(_crowd.bind(field, door))
	if field.people.ordered != _ordered:
		_ordered = field.people.ordered
		if _ordered >= 0 and _ordered != field.people.room:
			_room(field, "%x" % _ordered)
			_wants.append(_crowd.bind(field, "%x" % _ordered))
	_scenes.step(field.data, field.people.room, field.people.scene, int(field.state.after[0]) if field.state.after else 0)
	_stage.step(field, _scenes.next, func(id: String) -> void:
		_room(field, id)
		_wants.append(_crowd.bind(field, id)), _comes_in)
	PortKnown.throw_away()
	_soon(field)
	_party_in -= 1
	if field.fights and _party_in <= 0:                  # a fight can begin at any time
		_party_in = PARTY_AGAIN
		_fighter(field, 1, 0, 0)
		for p: Array in field.state.party:
			_fighter(field, p[0], 0, 0)
		for mark: String in [PortFightShow.TARGET, PortFightShow.SPARK, PortFightShow.SWING]:
			if field.people.show_figures:
				_mark(field, mark)
	if field.people.dark >= 1 and not _fights_ready:
		_fights_begin_soon(field.data)
	foes(field)
	_some_wants(EACH_ROUND)


## In the dark between two rooms, once: what the first fight would otherwise put together in the round in which it begins. Not before other threads have read the tables.
func _fights_begin_soon(data: String) -> void:
	for name_of: String in ["missiles", "link_figures", "used_things", "miracles"]:
		var path := data.path_join("battle/%s.json" % name_of)
		if not PortKnown.have(PortKnown.tried(path)) and FileAccess.file_exists(path):
			return
	_fights_ready = true
	PortMissiles.figures_of(data)
	if DisplayServer.get_name() != "headless":
		PortFightZoom.read_cloud(data)


## Whom the coming fight is against, as soon as scripts name them: their figures, movements and blows, and its room.
func foes(field: PortField, at_once := false) -> void:
	var fight: Dictionary = field.people.days.fight
	if not is_same(fight, _fight):
		_fight = fight
		_foes = 0
	var many: int = fight.order.size() if fight.get("order") else 0
	if many != _foes:
		if not _foes:
			PortSheets.order(field.data, "fight", field.mods)
		_foes = many
		if many and field.people.show_figures:
			for file: String in PortSigns.files(field.state.party.size() > 0):
				_wants.append(_mark.bind(field, file))
		for o: Dictionary in fight.get("order", []):
			_wants.append(_fighter.bind(field, o.who, int(o.words[1]) >> 16 & 255, int(o.words[2]) >> 16 & 31, int(o.words[0]) >> 16 & 0xffff))
		if many:
			_fights_in(field, int(fight.room))
	if at_once:
		_some_wants(_wants.size())


## Orders the next few of what is wanted.
func _some_wants(many: int) -> void:
	for i in mini(many, _wants.size()):
		var one: Callable = _wants.pop_front()
		if one.call():
			_wants.append(one)


## Who is in a room and whom its scripts bring, once those have been read. true = not yet.
func _crowd(field: PortField, id: String) -> bool:
	var path := field.data.path_join("scripts/rooms/%s.json" % id)
	if not field.people._rooms_read.has(id.hex_to_int()) and not PortKnown.have(path):
		PortKnown.order_one(path)
		return true
	people_of(field, id, true)
	return false


## The room of a fight, unless he stands in it.
func _fights_in(field: PortField, room: int) -> void:
	var to := field.fight_place(room)
	if to != field.people.room:
		_place = "%x" % to
		_room(field, _place)
		if not field.people._rooms_read.has(to):
			PortKnown.order_one(field.data.path_join("scripts/rooms/%s.json" % _place))


## Has a room read, with its noises; those behind the door, of a script and of a fight may wait beside each other.
func _room(field: PortField, id: String) -> void:
	PortStock.order_room(field.data, id, field.mods, [_door, "%x" % _ordered if _ordered >= 0 else "", _place] + _stage.rooms)
	field.people.sound.ready_set("r" + id)


## A creature that is here may touch him: then the round of the fight is the one in which it is decided. So whom its scripts name as opponents is read before,
## once for each kind while he is in the room, as soon as somebody else has read its scripts. true = it was looked at now.
func _wild(field: PortField, one: PortPeople.One) -> bool:
	var b := one.actor as PortBeast
	var n := one.id & 0xffff
	if not b or not b.behaviour or not field.fights or field.fight or not field.people.wild._sets.has(n) or _beasts.has([n, b.behaviour]):
		return false
	if not TABLES.all(func(f: String) -> bool: return PortKnown.have(field.data.path_join(f))):
		return false                                     # without them _fighter orders no blows, and he is looked at only once
	_beasts[[n, b.behaviour]] = true
	var named := false
	for kind: Variant in field.people.wild._sets[n].get(str(b.behaviour), {}).values():
		for words: Variant in (kind.values() if kind is Dictionary else []):
			if words is Array and words and words[0] is float:
				named = _against(field, words) or named
	if named:
		_fights_in(field, 0xffff)
	return true


## Everybody a script names as an opponent. true = there is one.
func _against(field: PortField, words: Array) -> bool:
	var named := false
	var i := 3
	while i < words.size() - 4:
		var w := int(words[i])
		if w & 255 == AGAINST and w >> 16 & 1 and w >> 8 & 255 == 4:
			_wants.append(_fighter.bind(field, int(words[i + 1]) & 0xffff, int(words[i + 3]) >> 16 & 255, int(words[i + 4]) >> 16 & 31))      # in the next rounds: three at once were 8 ms
			named = true
		i += 1 + (w >> 8 & 255 if w & 255 < 0xf0 else 0)
	return named


## In a fight, once a round: when somebody's gauge is nearly full, what the film of his volty attack needs, bit by bit.
func films(field: PortField) -> void:
	_order_in -= 1
	if _order_in <= 0 and _orders:
		_order_in = APART
		_orders.pop_front().call()
	if _orders:                                          # one fighter's film after the other
		return
	for f in field.fight.fighters:
		var a := f.actor as PortFighter
		if a.volty and a.volty.now() >= NEARLY_FULL and not _filmed.has(a.get_instance_id()):
			if PortFilm.read_ahead(field, f, _orders):
				_filmed[a.get_instance_id()] = true
				return


## One person a round: whose part of the day is about to end may come in here next, or into a room behind one of the doors here (1023).
func _soon(field: PortField) -> void:
	var all: Array = field.people.ones.values()
	if not all or not field.people.show_figures:
		return
	_whom = (_whom + 1) % all.size()
	var one: PortPeople.One = all[_whom]
	if _here != field.people.room:
		_here = field.people.room
		_beasts.clear()
		for other: PortPeople.One in all:                  # other rooms are near now: nobody waits for his turn
			_due(field, other)
	for beast in field.people.here():                      # one kind a round; waiting for its turn among all people took up to five seconds
		if _wild(field, beast):
			break
	_due(field, one)


## Has somebody read whose part of the day ends soon, if the next one has him near.
func _due(field: PortField, one: PortPeople.One) -> void:
	if _ends_soon(field, one) and _told.get(one.id) != one.ends and _comes_near(field, one):
		_told[one.id] = one.ends
		_walker(field, one.id, maxi(one.clothes, 1))


## Is somebody who is not here near the end of his part of the day?
func _ends_soon(field: PortField, one: PortPeople.One) -> bool:
	var rest := one.ends - field.state.second()
	return not one.actor and one.plan != null and rest > 0 and rest < SOON and one.id != PortDays.EVENT


## Does the next part of his day have him in this room or behind one of its doors?
func _comes_near(field: PortField, one: PortPeople.One) -> bool:
	var to := next_room(one)
	return to == field.people.room or to != PortPeople.NOWHERE and field._doors.any(func(d: Array) -> bool: return d[2] and str(d[2]).hex_to_int() == to)


## The room of the next part of his day, read out of his plan without running it: command c1, of which each part has one at most. Without it he stays where he is.
static func next_room(one: PortPeople.One) -> int:
	var words := one.plan.words
	var i := one.plan.pc
	if i <= 0 or i >= words.size():
		return one.room
	i += 1 + (int(words[i]) >> 8 & 255 if int(words[i]) & 255 < 0xf0 else 0)
	while i < words.size():
		var w := int(words[i])
		if w & 255 == 0xf0:
			break
		if w & 255 == ROOM_OF:
			var bits := w >> 16 & 255
			return int(words[i + (w >> 8 & 255)]) & 0xffff if bits & 2 and not bits & 0x80 else PortPeople.NOWHERE
		i += 1 + (w >> 8 & 255 if w & 255 < 0xf0 else 0)
	return one.room


## Where his plan has him at this second of the day, also when parts of it have ended since it was looked at: in a fight the clock goes on and the plans wait. Like next_room it only reads.
static func room_at(one: PortPeople.One, second: int) -> int:
	if not one.plan or one.ends < 0 or one.ends > second:
		return one.room if one.piece else PortPeople.NOWHERE
	var words := one.plan.words
	var i := one.plan.pc
	var to := one.room
	if i > 0 and i < words.size():
		i += 1 + (int(words[i]) >> 8 & 255 if int(words[i]) & 255 < 0xf0 else 0)
		while i < words.size():
			var w := int(words[i])
			if w & 255 == 0xf0 and (w >> 8 & 0x1ffff) * 60 > second:
				break
			if w & 255 == ROOM_OF:
				var bits := w >> 16 & 255
				to = int(words[i + (w >> 8 & 255)]) & 0xffff if bits & 2 and not bits & 0x80 else PortPeople.NOWHERE
			i += 1 + (w >> 8 & 255 if w & 255 < 0xf0 else 0)
	return to


## The room he comes back to after a fight, while the result is up: who is there by now, and his own movements. What a long fight and the film of a volty attack read may have pushed them out
## of the stores, and all that was then missing was read in the round in which the room comes back.
func behind(field: PortField, id: String) -> void:
	people_of(field, id, true)
	var file := PortPeople.figure_of(field.data, 1, maxi(field.people.led.clothes, 1))      # his own clothes: what a scene had put on him before the fight is off when he comes back (field.gd, _between)
	if file:
		var sets: Dictionary = field.jack.moves.sets
		PortMoves.order(field.data, file, sets.keys().map(func(place: int) -> String: return sets[place] if place else PortMoves.usual(field.data, file)))


## Everybody who is in that room at this hour or comes there soon, and whom its scripts bring. in_turn: a few each round, not all now.
func people_of(field: PortField, id: String, in_turn := false) -> void:
	if not field.people.show_figures:
		return
	var number := id.hex_to_int()
	for one: PortPeople.One in field.people.ones.values():
		if one.id != PortDays.EVENT and room_at(one, field.state.second()) == number or _ends_soon(field, one) and next_room(one) == number:
			_wants.append(_walker.bind(field, one.id, maxi(one.clothes, 1)))
	for words: Array in field.people.scripts_of_room(number).values():
		var i := 3
		while i < words.size() - 1:
			var w := int(words[i])
			if w & 255 == BRINGS and w >> 16 & 1 and int(words[i + 1]) & 0xffff > 1000:
				_wants.append(_walker.bind(field, int(words[i + 1]), 1))
			if field.fights and w & 255 == AGAINST and w >> 16 & 1 and w >> 8 & 255 == 4 and i + 4 < words.size():
				_wants.append(_fighter.bind(field, int(words[i + 1]) & 0xffff, int(words[i + 3]) >> 16 & 255, int(words[i + 4]) >> 16 & 31))
			i += 1 + (w >> 8 & 255 if w & 255 < 0xf0 else 0)
	if not in_turn:
		_some_wants(_wants.size())


## As he looks in fights, with what he holds, his attacks and the script he fights by (brain: which of them).
func _fighter(field: PortField, who: int, wanted: int, variant: int, brain := 1) -> void:
	PortKnown.order_one(field.data.path_join("battle/attacks/%d.json" % who))
	var scripts := field.data.path_join("battle/scripts.json")
	if PortKnown.have(scripts):
		var by: String = PortKnown.json(scripts).get(str(who), {}).get(str(maxi(brain, 1)), "")
		if by:
			PortBrain.order(field.data.path_join("battle/scripts/%s.bin" % by))
	var one := field.people._one(who)
	var model := PortFight.model_of(field.data, who, wanted, one.clothes if one else 0)
	_figure(field, who, model)
	var held := field.data.path_join("battle/held.json")
	var from := field.data.path_join("battle/persons.json" if who < 0x131 else "battle/creatures.json")
	var things := field.data.path_join("battle/things.json")
	var sets := field.data.path_join("battle/sets.json")
	var missiles := field.data.path_join("battle/missiles.json")
	if [held, from, things, sets, missiles].any(func(path: String) -> bool: return not PortKnown.have(path)):
		return
	var record: Dictionary = PortKnown.json(from).get(str(who), {})
	if who >= 0x131:
		record = record.get(str(variant), record.get("0", {}))
	var worn: Array = field.state.worn_by(who) if field.state.worn.has(who) else record.get("worn", []).map(func(x: Array) -> int: return int(x[0]))
	var sort := 0
	for thing: int in worn:
		var how: Array = PortKnown.json(held).get(str(thing), [])
		if how:
			_figure(field, int(how[0]), 1)
		var weapon: Dictionary = PortKnown.json(things).get(str(thing), {})
		if weapon.get("kind", 0) == 1 and not sort:
			sort = int(weapon["weapon"]["sort"])
	var set_name := "%d_3_%d" % [PortPeople.file_of(who), PortFight.set_in(PortKnown.json(sets), who, model, sort)]
	PortBlows.order(field.data, set_name)
	var flies: Dictionary = PortKnown.json(missiles)
	for rows: Array in flies.get("sent", {}).get(set_name, {}).values():      # what his attacks send off
		for r: Dictionary in rows:
			var info: Dictionary = flies["figures"].get(str(int(r["figure"])), {})
			if info and field.people.show_figures and PortStock.there(field.data, "persons", str(int(info["file"]))):      # some have no body, only sparks
				var body := str(int(info["file"]))
				_mark(field, body)
	_shown_by(field, set_name)
	var file := PortPeople.figure_of(field.data, who, model)
	if file:
		PortMoves.order(field.data, file, [PortMoves.usual(field.data, file), set_name])


## What the ordinary attacks of that set of movements only show (shown.gd).
func _shown_by(field: PortField, set_name: String) -> void:
	var path := field.data.path_join("battle/shown.json")
	if not field.people.show_figures or not PortKnown.have(path):
		return
	for rows: Array in (PortKnown.json(path)["sets"] as Dictionary).get(set_name, {}).values():
		for r: Dictionary in rows:
			_mark(field, str(int(r["file"])))


## A figure that only shows something: its body, its movements and its sources of particles.
func _mark(field: PortField, file: String) -> void:
	if PortStock.there(field.data, "persons", file):
		PortStock.order_person(field.data, file, field.mods)
		PortMoves.order(field.data, file, [PortMoves.usual(field.data, file), file + "_5_1"])
		PortKnown.order_one(field.data.path_join("particles").path_join("f_" + file + ".json"))


## Somebody who will walk about in a room: his figure, its nodes, its usual movements and those his record adds (people.gd `_make`), and his own scripts. Not for who fights: one figure has one task at a time, and his set of the fight would be left out.
func _walker(field: PortField, who: int, clothes: int) -> void:
	var file := _figure(field, who, clothes)
	if not field.people._own.has(who):
		PortKnown.order_one(field.data.path_join("scripts/people/%d.json" % who))
	if who >= 1000 and not field.people.wild._sets.has(who & 0xffff):      # what a creature lives by
		PortKnown.order_one(field.data.path_join("scripts/wild/%d.json" % (who & 0xffff)))
	if who < 1000 and field.people.show_figures and _worn._known.get(who, true):
		_wants.append(_worn.order.bind(field, who))
	var one := field.people._one(who)
	var names := [PortMoves.usual(field.data, file)] if file else []
	for place: int in one.sets if one and file else {}:
		names.append("%d_%d_%d" % [PortPeople.file_of(who), {0: 1, 1: 2, 3: 5}[place], one.sets[place]])
	if file:
		PortMoves.order(field.data, file, names)


## Somebody a scene brings, in these clothes (PortStageAhead.NOT_SAID: his own), with sets of movements laid on him. false = not yet: one figure has one task at a time.
func _comes_in(field: PortField, who: int, clothes: int, sets: Array) -> bool:
	var one := field.people._one(who)
	if clothes == PortStageAhead.NOT_SAID:
		clothes = one.wears if one and one.wears else one.clothes if one else 1
	var file := PortPeople.figure_of(field.data, who, maxi(clothes, 1))
	if not file:
		file = PortPeople.figure_of(field.data, who, 1)
	if not file:
		return true
	if PortMoves.reading(file):
		return false
	if who & 0xffff != 1:                                # Jack is there
		_figure(field, who, maxi(clothes, 1))
	if who < 0x10000 and not field.people._own.has(who):
		PortKnown.order_one(field.data.path_join("scripts/people/%d.json" % who))
	PortMoves.order(field.data, file, [PortMoves.usual(field.data, file)] + sets.map(func(n: String) -> String: return "%d_%s" % [PortPeople.file_of(who), n]))
	return true


## Has the figure of somebody in these clothes read; if there is none, in their first ones. Returns its folder, "" = there is none.
func _figure(field: PortField, who: int, clothes: int) -> String:
	var file := PortPeople.figure_of(field.data, who, clothes)
	if not file:
		file = PortPeople.figure_of(field.data, who, 1)
	if file and field.people.show_figures:
		PortStock.order_person(field.data, file, field.mods)
		PortKnown.order_one(field.data.path_join("particles/f_%s.json" % file))      # what glitters on him; most have none
		if not PortHair._files.has(file):
			PortKnown.order_one(field.data.path_join("hair/%s.json" % file))
	return file
