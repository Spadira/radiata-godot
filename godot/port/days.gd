class_name PortDays
extends RefCounted
## What carries the story on: the night with everybody's plans for the next day, the groups of flags, the party, things, and what follows a fight.

const EVENT := 265                 # nobody: the scripts that start a scene when its day has come; always where Jack is
const YEAR := 365 * PortState.DAY  # length of a year in rounds

var state: PortState  # flags, variables, clock
var people: PortPeople  # everybody in the room, and the script machine
var night := 0                     # one is wanted: 1 without a word, 2 and 3 with the picture going dark
var dealing := false               # it is night just now
var fight := {}                    # the one that was described: room, result it will have, who began it
var fighting := false              # and it is to begin
var fight_room := 0                # where fights take place in this part of the field
var last_fight := 0                # how the last one went: 100h won, 200h lost
var back := -1                     # the room he comes back to after a fight: the one it began in (field.gd _begin_fight), or what command 1c names during it
var _to := -1                      # the hour he wakes up at
var _marks := {}                   # somebody -> the flag that says they are there
var _nights := {}  # number -> script of the night
var _groups_of_things := {}        # thing -> weapon, armour, accessory..
var _groups: Array = []            # [number, dealt again each night, kind, on at the start, flags]
var _again: Array = []             # who chooses once more, because somebody else took their person


## Reads scripts of the night and groups of flags; false when they were not exported.
func open(data: String) -> bool:
	for x: Array in [["nights", "_nights"], ["groups", "_groups"]]:
		var path := data.path_join("scripts/%s.json" % x[0])
		if not FileAccess.file_exists(path):
			return false
		set(x[1], PortKnown.take(path))
	return true


## The words of a script of the night; [] if there is none with this number.
func words_of(number: int) -> Array:
	return _nights.get(str(number), [])


## FlagGroups_Begin: a new game.
func begin() -> void:
	for g: Array in _groups:
		if g[3]:
			_put(g, int(g[3]))


## How many flags of a group are on.
func _on(g: Array) -> int:
	var n := 0
	for f: float in g[4]:
		n += state.flags[int(f)]
	return n


## So many flags of a group on, which ones is chance (FlagGroup_SetCount).
func _put(g: Array, want: int) -> void:
	var n := _on(g)
	want = clampi(want, 0, g[4].size())
	for i in absi(want - n):
		var flag := _pick(g[4], int(want < n))
		if flag >= 0:
			state.flags[flag] = int(want > n)


## A flag that is on (1) or off (0), the first one from a place by chance onwards; -1 = none (FlagGroup_PickRandom).
func _pick(all: Array, on: int) -> int:
	var from := randi() % all.size()
	for i in all.size():
		var flag := int(all[(from + i) % all.size()])
		if state.flags[flag] == on:
			return flag
	return -1


## Command e1: 0 how many there are, 1 on now, 2 on at the start.
func ask(number: int, what: int) -> int:
	for g: Array in _groups:
		if int(g[0]) == number:
			return [g[4].size(), _on(g), int(g[3])][what] if what < 3 else 0
	return 0


## The same by the group's number.
func put(number: int, want: int) -> void:
	for g: Array in _groups:
		if int(g[0]) == number:
			_put(g, want)


## FlagGroups_NewDay: 0 at night, 80h after each door.
func deal(which: int) -> void:
	for g: Array in _groups:
		if int(g[2]) & 0x80 == which:
			match int(g[2]) & 127:
				1: _put(g, g[4].size())
				2: _put(g, _on(g) + 1)


## Command c5: Jack wakes up on this day at this hour. The night itself adds a day.
func wake(word: int, how: int) -> void:
	var day := word >> 16 & 0xffff
	var hour := word >> 8 & 255
	var minute := word & 255
	var t := state.clock
	if day:
		day = (t / PortState.DAY if day == 0xffff else day) - 1
		if day < 0:                                      # -1 = it stays, so the first morning is day 1
			day = 0
	else:
		day = t / PortState.DAY
	if hour == 255:
		hour = t / PortState.HOUR % 24
	if minute == 255:
		minute = t / 3600 % 60
	_to = posmod((day + 1) * PortState.DAY + hour % 24 * PortState.HOUR + minute % 60 * 3600, YEAR)
	night = {1: 3, 2: 2}.get(how & 3, 1)


## People_NewDay. Afterwards everybody has the plan their script of the night has given them, or none.
func new_day() -> void:
	dealing = true
	if _to >= 0:
		state.clock = _to
		_to = -1
	for who: int in people._book:                        # how often they were spoken to and kicked begins anew for the few whose scripts want it so (value 23)
		if people._book[who].get(0x23, 0):
			people._book[who].erase(0x0f)
			people._book[who].erase(0x10)
	for who: int in people._book:                        # what each is doing now (value 11 hex) ends
		people._book[who].erase(0x11)
	state.flags[0x144] = 0
	state.previous_plans.clear()
	for one: PortPeople.One in people.ones.values():         # the story director too: his script of the night gives him the plan of this side of the story
		if one.number and one.id >= 0 and one.id < PortRecords.PEOPLE:
			state.previous_plans[one.id] = one.number
		var stays := people.in_scene(one)
		if stays:
			people.scripts.stop_all_of(one.id)
		else:
			people._leave(one)
		one.renewed = one.number and one.loads > 0       # a plan that is not off the disc yet outlives the night, with its weight and giver (Person_DropPlan, bit 0 of +332)
		if not one.renewed:
			one.number = 0
			one.weight = 0
			one.giver = 0
		one.plan = null
		one.put_at = []
		one.ends = -1
		if not stays:
			one.room = PortPeople.NOWHERE
	for g: Array in _groups:
		if g[1]:
			var n := _on(g)
			_put(g, 0)
			_put(g, n)
	deal(0)
	_play(1000, 0)
	_play(0, 0)
	for who: int in people.ones.keys():
		_play(who, who)
	for guard in 200:
		if not _again:
			break
		var who: int = _again.pop_front()
		_play(who, who)
	for one: PortPeople.One in people.ones.values():     # no script of the night gave these a plan of more weight
		if one.renewed:
			one.renewed = false
			people.give_plan(one, one.number, one.weight)
	dealing = false


## Runs a script of the night to its end at once, for this person.
func _play(number: int, who: int) -> void:
	var words := words_of(number)
	if not words:
		return
	var r := PortScripts.open(words, 11, number, who)
	for guard in 2000:                                   # nothing in them waits for anything but the next picture
		people.scripts.run(r)
		if not r.pc:
			return
	push_warning("the script of the night %d has no end" % number)


## Command c0 at night: what weighs as much stays, and who gave the old plan chooses once more (Person_SetPlan).
func give(one: PortPeople.One, number: int, weight: int, by: int) -> void:
	if weight <= one.weight:
		return
	if one.giver and one.giver != one.id:
		_again.append(one.giver)
	one.weight = 0
	one.renewed = false
	people.give_plan(one, number, weight)
	one.giver = by


## Command 18, Party_Join and Party_Remove.
func party(who: int, how: int, stays: bool) -> void:
	if who <= 0 or who > 304:
		return
	var at := -1
	for i in state.party.size():
		if state.party[i][0] == who:
			at = i
	match how:
		0:
			if at >= 0 and (stays or not state.party[at][1]):
				state.part(at)
				if state.marked == who:                  # the mark goes with his place; whoever comes back has none
					state.marked = 0
				if state.records.has(who):               # all that is at work on him ends, an ailment too (EffectOf_Ailment_Undo)
					state.records[who]["ailment"] = 0
				PortCompanion.gives_back(state, people.data, who)
				PortBonus.renew(state, people.data, who)
		1:
			if at < 0 and state.party.size() < 5:
				state.join(who, stays)
				PortCompanion.comes_back(state, people.data, who)
				PortBonus.renew(state, people.data, who)
		2: state.leads = who
		3: state.marked = who if at >= 0 and state.place_of(at) < 4 else 0      # the others lose it, also when he is not with us (Cmd18_Party)


## Command 19: gives, takes, names or empties. The answer is how many it really were.
func things(who: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> int:
	if who < 0 or who >= PortRecords.PEOPLE:             # Cmd19_Items has no inventory record for this actor
		return -1
	var has: Dictionary = state.things.get_or_add(who, {})
	var how := bits >> 1 & 3
	if how == 3 or not a:
		has.clear()
		state.lies.erase(who)
		state.worn.erase(who)
		state.worn_slots.erase(who)
		state.marks.erase(who)
		state.lent.erase(who)
		return 0
	var item := int(a[0]) & 0xffff
	var many := int(a[0]) >> 16 & 0xffff
	if bits & 0x80:
		many = people.scripts.read(many, r)
	if how != 2 and bits & 0x40:
		item = people.scripts.read(item, r)
	item = people.scripts.thing(item, r)                 # Cmd19 resolves the low word even for a destination variable
	if how == 2:
		var there := PortPersonValues.thing_at(state, people.data, who, many)
		people.scripts.write(item, there, r)
		return 0 if there else -2
	var moved := PortBag.add(state, people.data, who, item, many if how == 0 else -many)
	if bits & 0x20 and how == 0 and a.size() > 1 and int(a[1]) & 1 and has.has(item):       # it may be left behind when they are defeated
		var slots := PortBag.marked(state, who, item).duplicate()
		if 0 not in slots:
			slots.push_front(0)
		state.marks.get_or_add(who, {})[item] = slots
	if how == 1:
		PortBonus.renew(state, people.data, who)
	# Cmd19 reports the signed inventory delta in the requested direction.
	return -moved if many < 0 else moved


## Command 1a: a thing in or out of use. 1 = in use, and what they wear of the same group is taken off; more = in use as well (Person_UseSkill).
func wear(who: int, bits: int, w: int, r: PortScripts.Run = null) -> void:
	var item := people.scripts.thing(w & 0xffff, r) if r else w & 0xffff      # it may stand in a variable, too
	var how := w >> 16 & 255
	if not bits & 2 or not state.things.get(who, {}).has(item):
		return
	if not _groups_of_things:
		var path := people.data.path_join("battle/things.json")
		if FileAccess.file_exists(path):
			var all: Dictionary = PortKnown.json(path)
			for n: String in all:
				_groups_of_things[int(n)] = int(all[n]["kind"])
	var on: Dictionary = state.worn.get_or_add(who, {})
	if how == 1:
		for n: int in on.keys():
			if _groups_of_things.get(n, 0) == _groups_of_things.get(item, 0):
				on.erase(n)
				state.worn_slots.get(who, {}).erase(n)
	if how:
		on[item] = maxi(state.wears(who, item), 1)
		_look_of(who, item)
	else:
		on.erase(item)
		state.worn_slots.get(who, {}).erase(item)
	PortBonus.renew(state, people.data, who)


## In the menu: one thing in use instead of another, 0 = instead of nothing (MenuWornList_Pressed).
func change(who: int, old: int, item: int) -> void:
	if not state.things.get(who, {}).has(item):
		return
	var before: Array = state.worn.get(who, {}).keys()
	if old:                                              # what the old one gave goes first: HP above what is left without it are lost, the new one heals nothing (Items_EndEffect, Items_StartEffect)
		PortBag.put_on(state, who, old, -1)
		PortBonus.renew(state, people.data, who)
	PortBag.put_on(state, who, item, 1)
	var on: Dictionary = state.worn[who]
	if old and not on.has(old) and not item in before:   # it takes the place of the old one: of two ornaments each keeps its line
		var now := {}
		for n: int in before:
			var m := item if n == old else n
			now[m] = on[m]
		state.worn[who] = now
	PortBonus.renew(state, people.data, who)
	if who == state.leads:
		PortCombo.check(state, people.data)
	if who == 1:                                         # in the menu only his armour changes the figure
		_look_of(who, item)


## Whoever puts on armour with a figure of its own looks like that from now on (Person_NoteArmourFigure). It is only noted: the field changes Jack's picture, all others have it on when they are made the next time.
func _look_of(who: int, item: int) -> void:
	var number := figure_with(people.data, item)
	if who != 1:
		if number and people.ones.has(who):
			people.ones[who].clothes = number
	else:
		if number and number != people.led.clothes:
			people.led.clothes = number
			people.led.wears = 0                             # putting on other armour changes the figure at once, also in a scene's outfit (Shop_PutOn)


## The number of the figure somebody has with this armour; 0 = it says nothing about it, or it is no armour.
static func figure_with(data: String, item: int) -> int:
	return int(PortBag.more(data).things.get(str(item), [0, 0, 0, 0])[3]) & 255 if int(PortBag.thing(data, item).get("kind", 0)) == 2 else 0


## Thrown away. place: which of several equal pieces, the last word of its line (PortBag.entries).
func lose(who: int, item: int, many: int, place := -1) -> void:
	if PortBag.single(people.data, item):
		for i in many:
			PortBag.take_piece(state, who, item, false, place)
	else:
		PortBag.add(state, people.data, who, item, -many)
	state.flags[PortUse.USED] = 1


## How many pieces of a thing somebody has; thing 0 = how many places are taken in both of his lists (Cond_Items).
func count(who: int, item: int) -> int:
	var has: Dictionary = state.things.get(who, {})
	return has.get(item, 0) if item else PortBag.places(state, people.data, who) + PortBag.places(state, people.data, who, true)


## Flag that is on while this person is there; noted by a command of the scripts (Cmde0_ActorNote). It is forgotten when his figure leaves.
func mark(who: int, flag: int) -> void:
	_marks[who] = flag


## His figure leaves, and the note about him with it (FieldPeople_ForgetNote 00385a20). Else his namesake in another room would clear the flag when beaten.
func forget(who: int) -> void:
	_marks.erase(who)


## Command 16: the place, three ways to end, and which scene goes on afterwards. How the last fight went is forgotten with it, until this one is over (Cmd16_FightSetup).
func describe(a: PackedInt64Array, r: PortScripts.Run) -> void:
	if not state.flags[PortState.FIGHT_ON]:              # the order of a fight that is on is locked
		last_fight = 0
	var k := 3
	var rules := []                                      # how it is won, lost or over
	for i in 3:
		var n := int(a[2]) >> 8 * i & 255
		rules.append([n, int(a[k]) if n and k < a.size() else 0])
		k += int(n > 0)
	if k + 1 >= a.size():
		return
	var then := int(a[k + 1])
	state.after = [then & 0xffff, then >> 16 & 0x7fff]
	fight = {scene = maxi(int(a[k]) & 0xffff, 1), room = int(a[0]) & 0xffff, by = _marks.get(r.who, -1), makes_room = then >> 31 & 1 == 1, against = [], music = int(a[0]) >> 16 & 0xffff, surprise = int(a[1]) & 1 == 1, lesson = int(a[1]) & 2 != 0, rules = rules, order = []}


## Command 17: one more. People come only once, creatures as often as they are named; w: place and script, model, side and the rest.
func against(who: int, copy: int, w: PackedInt64Array) -> void:
	if fight and who > 0 and w.size() > 2 and fight.order.size() < PortFight.MOST and (who > 0x130 or not fight.order.any(func(o: Dictionary) -> bool: return o.who == who)):
		var taken: Array = fight.order.filter(func(o: Dictionary) -> bool: return o.who == who)
		for o: Dictionary in taken:                      # who had this number moves to the lowest free one
			if o.copy == copy:
				var free := 0
				while taken.any(func(p: Dictionary) -> bool: return p.copy == free):
					free += 1
				o.copy = free
		fight.order.append({who = who, copy = copy, words = [w[0], w[1], w[2]]})
	if fight and who != state.leads and not state.party.any(func(x: Array) -> bool: return x[0] == who):
		fight.against.append(who)


## The jobs in state 1, offered or taken: two flags for each of the 50 (JobPage_Collect).
func jobs() -> Array:
	return range(1, 51).filter(func(n: int) -> bool: return state.flag(0x1d4c + 2 * (n - 1), 1) == 1)


## The fight is over (result: fight_end.gd). If it was won, whoever began it is gone for today.
func win(result := PortFightEnd.WON) -> void:
	fighting = false
	last_fight = result
	if result >> 8 & 0x7f == 1 and fight.get("by", -1) > 0:
		state.flags[fight.by] = 0
