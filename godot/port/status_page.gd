class_name PortStatusPage
extends PortPage
## One of the party: values and what is worn (MenuStatusValues_Write, MenuStatusWorn_Load). Only the leader's things can be changed, and not while flag 212 locks them.

const LINES := [1, 1, 2, 3, 3]     # two weapons, armour, two ornaments
const SECOND := 1                  # the line of the second weapon, which only some companions have
const ROOM := 4                    # lines for things on the page
const LOCKED := 0x212  # flag: nothing can be changed
enum {NAME, SKILL, THING, ATTACK, SUPPORT, COMMANDS, VOLTY}      # what a line of the page is; up and down lead through them in this order (MenuStatus_FillMenu)
const PLACES := 5  # attacks of a combo
const EMPTY := "----"  # a line without a thing
const OTHER := 0x0f  # noise of another person

var field: PortField
var party: Array = []  # persons one can look at
var which := 0  # of them
var turned := 0                    # the way the last change went: 1 to the next, -1 to the one before
var _what: Array = []  # what each line is: [one of the names above, number among its kind from 0]
var _back := {NAME: [THING, 0], SKILL: [ATTACK, 0]}      # where right leads from the two lines at the left: the line one came from (MenuStatus_Pressed)
var _for_party := false             # the half of the commands that was looked at last
var _values: Label  # numbers
var _more: Label  # ability
var _name: Label  # whose page it is
var _moves: Label                 # the combo
var _worn: Rows  # things, combo, skills and what comes behind them
var _box := Rows.new(8, 320, 20)   # what fits the line
var _fits: Array = []              # things in it
var _about: Label  # explains the thing
var _offered: Array = []           # [thing, whose, worn] of a companion


## Begins with that one of the party, 0 = the leader.
static func open(of: PortField, person := 0) -> PortStatusPage:
	var p := PortStatusPage.new()
	p.field = of
	p.party = PortMenu.seen_of(of.state)
	p.which = clampi(person, 0, p.party.size() - 1)
	return p


## Values at the left, things and attacks in the middle, the list of what fits at the right.
func _ready() -> void:
	_name = words("", 28, GOLD)
	_values = words("", 22)
	_more = words("", 20)
	_about = words("", 18, GREY)
	_moves = words("", 20)
	_moves.custom_minimum_size.y = 140
	_about.custom_minimum_size = Vector2(330, 110)
	_worn = Rows.new(2 + LINES.size() + PLACES + 2, 330, 20)
	_worn.has_pages = false
	_box.full_rolls = true
	list = _worn
	var left := column([_name, _values, _more], 14)
	left.custom_minimum_size.x = 290
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(left))
	both.add_child(box(column([words(said(field.data, "captions", 15, "Equipment"), 22, GOLD), _worn, _about, words(said(field.data, "captions", 17, "Attacks"), 22, GOLD), _moves])))
	both.add_child(box(_box))
	_box.lit = false
	_box.fill([])
	ground(column([both, words("%s: next in the party" % PortControls.called("LR", PortPad.by_pad), 16, GREY) if party.size() > 1 else Control.new()]))
	_draw_up()


## Person that is shown.
func _who() -> int:
	return party[which]


## What is in each of these lines, 0 = nothing.
func _lines() -> Array:
	var on := []
	var worn: Dictionary = field.state.worn.get(_who(), {})
	for n: int in worn:                                  # in the order they were put on in
		for i in int(worn[n]):
			on.append(n)
	var out := []
	for i in LINES.size():
		var of_kind := on.filter(func(n: int) -> bool: return int(PortMenu.things_of(field.data).thing(n).get("kind", 0)) == LINES[i])
		var n := i - LINES.find(LINES[i])
		out.append(of_kind[n] if n < of_kind.size() else 0)
	return out


## Name of a thing; a weapon with the steps of the smith.
func _thing(n: int) -> String:
	var name_of: String = PortMenu.things_of(field.data).thing(n).get("name", EMPTY) if n else EMPTY
	var forged := PortForge.step(field.state, _who()) if n and PortForge.adds(field.state, _who()) and int(PortMenu.things_of(field.data).thing(n)["kind"]) == 1 else 0
	return "%s+%d" % [name_of, forged] if forged else name_of


## A companion whose attacks, support, ability and ornaments the player chooses.
func _ours() -> bool:
	return PortExtras.pages and PortCompanion.is_one(field.state, _who())


## Writes the page anew. tried: a thing the values are also shown for, as if it were in the line of the cursor. Lines that cannot be changed are pale.
func _draw_up(tried := 0) -> void:
	var v := PortMenu.values_of(field.state, field.data, _who())
	_name.text = PortMenu.name_of(field.data, _who())
	if v.record:
		var old := _four(v)
		var most := v.most_hp()
		var now := old
		if tried:
			var line := _line()
			var on := field.state.worn_by(_who())
			on.erase(line)
			on.append(tried)
			PortMenu.try_on(v, field.data, on, field.state.clock)
			now = _four(v)
		var next := PortMenu.to_next(v, _who())
		var rows := PackedStringArray(["LV  %d" % int(v.record["level"]), "EXP  %d" % int(v.record["experience"]), "Next LV  %d" % next if next >= 0 else "", "HP  %d / %d%s" % [int(v.record["hp"]), most, "  >  %d" % v.most_hp() if v.most_hp() != most else ""], ""])
		for i in 4:
			rows.append("%s  %d%s" % [said(field.data, "captions", i, ["STR", "DEF", "EVA", "LCK"][i]), old[i], "  >  %d" % now[i] if now[i] != old[i] else ""])
		_values.text = "\n".join(rows)
		var skill := int(v.record["ability"])
		_more.text = "%s\n%s" % [said(field.data, "captions", 33, "Equipped Skill"), said(field.data, "abilities", skill, "None") + ("  LV %d" % int(v.record["ability_level"]) if skill else "")]
	_moves.text = "\n".join(_attacks(v))
	var before: Array = _what[_worn.at] if _worn.at < _what.size() else [NAME, 0]
	_collect(v)
	var at := _what.find(before)
	if at < 0:                                           # no such line any more: the one before it in the order of the page (MenuStatus_Redraw)
		at = maxi(_what.filter(func(w: Array) -> bool: return w[0] < before[0] or w[0] == before[0] and w[1] < before[1]).size() - 1, 0)
	_worn.fill(_what.map(_line_of), at)
	_explain(tried)


## The lines this person has: name, skill, what he wears without gaps, the attacks of the combo, then support (ours, for companions), commands (the leader's) and volty attacks.
## A second weapon has a line only when he wears one, and only when four lines are enough: the original leaves out the second ornament then, but here that is the line where the player
## gives it to him (MenuStatusWorn_Load).
## An empty line for a thing is there only while there is something to put on it, and one for the attacks also while there are none.
func _collect(v: PortFightValues) -> void:
	_what = [[NAME, 0], [SKILL, 0]]
	var on := _lines()
	for i in LINES.size():
		if on[i] or i != SECOND and _may_change(i) and _to_put_on(i):
			_what.append([THING, i])
	if _what.size() > 2 + ROOM:
		_what.erase([THING, SECOND])
	var leads: bool = _who() == field.state.leads
	var many := _attacks(v).size()
	for i in maxi(many, int(leads and not v.weapon.is_empty() or _ours())):
		_what.append([ATTACK, i])
	if _ours():
		_what.append([SUPPORT, 0])
	if leads and field.state.flags[PortCommandsPage.SHOWN]:
		_what.append([COMMANDS, 0])
	if PortVoltyPage.has(field, _who()):
		_what.append([VOLTY, 0])


## May the thing in line i of LINES be changed? The leader's, unless the story forbids it; of a companion the ornaments.
func _may_change(i: int) -> bool:
	return _who() == field.state.leads and not field.state.flags[LOCKED] or _ours() and LINES[i] == 3


## Is there anything for line i of LINES in the bag it is taken from? What he wears already does not count.
func _to_put_on(i: int) -> bool:
	if _ours():
		return PortCompanion.ornaments(field.state, field.data, _who()).any(func(e: Array) -> bool: return not e[2])
	return PortBag.entries(field.state, field.data, _who()).any(func(e: Array) -> bool: return not e[2] and int(PortBag.thing(field.data, e[0]).get("kind", 0)) == LINES[i])


## One line for the list: text, nothing at the right, can it be opened?
func _line_of(what: Array) -> Array:
	var leads: bool = _who() == field.state.leads
	match what[0]:
		NAME: return [PortMenu.name_of(field.data, _who()), "", false]
		SKILL: return [said(field.data, "captions", 34, "List of Skills"), "", leads or _ours()]
		THING: return [_thing(_lines()[what[1]]), "", _may_change(what[1])]
		ATTACK: return [said(field.data, "captions", 16, "Combo Settings"), "", leads or _ours()]
		SUPPORT: return ["Support", "", not PortCompanion.helps(field.state, field.data, _who()).is_empty()]
		COMMANDS: return [said(field.data, "captions", 41, "Commands"), "", true]
	return [said(field.data, "captions", 18, "Volty Attacks"), "", true]


## Explains the line under the cursor: skill, thing or attack; name, commands and volty attacks have nothing to say, nor has a companion's thing that the player cannot change (MenuStatus_ShowNote).
## tried: a thing out of the list of what fits instead.
func _explain(tried := 0) -> void:
	if tried or list == _box:
		_describe(_fits[_box.at])
		return
	var what: Array = _what[_worn.at]
	_about.text = ""
	if what[0] == THING:
		if _who() == field.state.leads or _may_change(what[1]):
			_describe(_line())
	elif what[0] == SKILL:
		_about.text = PortBag.more(field.data).about.get(str(int(PortRecords.of(field.state, field.data, _who()).get("ability", 0))), "")
	elif what[0] == ATTACK:
		var n := _attack_at(what[1])
		_about.text = "" if n < 0 else PortCompanion.called(field.state, field.data, _who(), n)[1] if _ours() else PortComboPage.called(field.data, int(PortMenu.values_of(field.state, field.data, _who()).weapon["weapon"]["sort"]), n)[1]


## Number of the attack in that place of the combo, -1 = none.
func _attack_at(place: int) -> int:
	var v := PortMenu.values_of(field.state, field.data, _who())
	var all: Array = PortCompanion.combo(field.state, field.data, _who()) if _ours() else field.state.combo(int(v.weapon["weapon"]["sort"])).filter(func(n: int) -> bool: return n >= 0) if v.weapon else []
	return all[place] if place < all.size() else -1


## The leader's combo with this weapon, by the names of the attacks.
func _attacks(v: PortFightValues) -> PackedStringArray:
	var out := PackedStringArray()
	if _ours():
		return PackedStringArray(PortCompanion.combo(field.state, field.data, _who()).map(func(n: int) -> String: return PortCompanion.called(field.state, field.data, _who(), n)[0]))
	if _who() != 1 or not v.weapon:
		return out
	var sort := int(v.weapon["weapon"]["sort"])
	for n: int in field.state.combo(sort):
		if n >= 0:
			out.append(PortComboPage.called(field.data, sort, n)[0])
	return out


## Explains thing n.
func _describe(n: int) -> void:
	var text := said(field.data, "things", n) if n else ""
	_about.text = "" if "???" in text and _who() != 1 else text      # companions' own things are question marks in the sheet


## In the list of what fits: how the values would change. Else: explains what is worn.
func _moved() -> void:
	if list == _box:
		_draw_up(_fits[_box.at] if _box.texts[_box.at][2] and not _box.texts[_box.at][1] else 0)      # what is worn already changes nothing
	else:
		_explain()


## The thing the cursor is at, 0 = none.
func _line() -> int:
	return _lines()[_what[_worn.at][1]] if _what[_worn.at][0] == THING else 0


## The four values as pages show them.
func _four(v: PortFightValues) -> Array:
	return [v.attack, PortShopPage.worn_defence(v), v.with_bonus("eva"), v.with_bonus("luk")]


## Left leads from the things to the name and from everything below them to the skill, right from these two back to the line one came from.
## The volty attacks lie to the right of the commands (MenuStatus_FillMenu, MenuStatus_Pressed).
func _sideways(by: int) -> void:
	if list != _worn:
		return
	var what: Array = _what[_worn.at]
	var to: Array = []
	if by < 0 and what[0] >= THING:
		var side := NAME if what[0] == THING else SKILL
		_back[side] = what
		to = [COMMANDS, 0] if what[0] == VOLTY and [COMMANDS, 0] in _what else [side, 0]
	elif by > 0 and what[0] == COMMANDS:
		to = [VOLTY, 0]
	elif by > 0 and what[0] < THING:
		to = _back[what[0]]
		if not to in _what:                              # this one has no such line
			to = _first_beside(what[0])
	if to in _what:
		_worn.at = _what.find(to)
		_worn.draw_up()


## Where right leads at first from the name (the first thing) and from the skill (the first line below the things), each of them the first line there is if it has none such (MenuStatus_FillMenu 004047c0).
func _first_beside(side: int) -> Array:
	var below := _what.filter(func(w: Array) -> bool: return w[0] > THING)
	return below[0] if side == SKILL and below else _what[2] if _what.size() > 2 else [side, 0]


## L1 and R1: the next one of the party; the cursor stays on the same line, or goes to the one before it where he has none like it (MenuStatus_Pressed, MenuStatus_Redraw).
func _turned(by: int) -> bool:
	if list == _worn and party.size() > 1:
		turned = by
		which = wrapi(which + by, 0, party.size())
		_back = {NAME: [THING, 0], SKILL: [ATTACK, 0]}   # the ways to the right are laid anew
		noise(OTHER)
		_draw_up()
	return true


## The thing of this line big.
func _square() -> bool:
	var n: int = _fits[_box.at] if list == _box else _line()
	if n:
		over(PortBigPage.open(_thing(n), PortBag.more(field.data).said.get(str(n), said(field.data, "things", n)), PortMore.picture_of(field.data, n)))
	elif list == _box:
		noise(REFUSE)
	return n != 0


## A line of things opens the list of what fits, a line of that list puts it on; the other lines open pages of their own: skills, combo, support, commands, volty attacks.
func _chosen(n: int) -> void:
	if list == _worn and _what[n][0] != THING:
		var next: PortPage
		match _what[n][0]:
			SKILL: next = PortAbilityPage.open(field, _who()) if _ours() else PortAbilityPage.open(field)
			ATTACK: next = PortCompanionPage.open(field, _who(), "circle") if _ours() else PortComboPage.open(field) as PortPage
			SUPPORT: next = PortCompanionPage.open(field, _who(), "select")
			COMMANDS: next = PortCommandsPage.open(field, _for_party)
			VOLTY: next = PortVoltyPage.open(field, _who())
		over(next, func(_a: Variant) -> void:
			if next is PortCommandsPage:
				_for_party = (next as PortCommandsPage).party
			_draw_up())
		return
	if _ours():
		_ornament(n)
		return
	if list == _worn:
		var kind: int = LINES[_what[n][1]]
		var all := PortBag.entries(field.state, field.data, _who()).filter(func(e: Array) -> bool: return int(PortBag.thing(field.data, e[0]).get("kind", 0)) == kind)
		_fits = all.map(func(e: Array) -> int: return e[0])
		if not _fits:
			return
		_box.fill(all.map(func(e: Array) -> Array: return [_thing(e[0]), "E" if e[2] else "", not e[2]]), 0)      # the hand begins at the top (MenuWornList_FillMenu)
		_look_at(_box)
		_moved()
		return
	field.people.days.change(_who(), _line(), _fits[n])
	_look_at(_worn)
	_draw_up()


## A line of a companion: his own ornaments and those in the leader's bag. The one in this line, chosen again, comes off.
func _ornament(n: int) -> void:
	var state := field.state
	if list == _worn:
		_offered = PortCompanion.ornaments(state, field.data, _who())
		_fits = _offered.map(func(o: Array) -> int: return o[0])
		if not _fits:
			return
		_box.fill(_offered.map(func(o: Array) -> Array: return [_thing(o[0]), "E" if o[2] else "", not o[2] or o[0] == _line()]), 0)
		_look_at(_box)
		_moved()
		return
	var o: Array = _offered[n]
	if o[2]:
		PortCompanion.take_off(state, field.data, _who(), o[0])
	elif not PortCompanion.put_on(state, field.data, _who(), _line(), o[0], o[1]):
		return
	_look_at(_worn)
	_draw_up()


## From the list back to the lines, from there out.
func _left() -> void:
	if list == _box:
		_look_at(_worn)
		_draw_up()
	else:
		close(null)


## This list has the cursor now.
func _look_at(rows: Rows) -> void:
	list = rows
	_worn.lit = rows == _worn
	_box.lit = rows == _box
	if rows == _worn:
		_box.fill([])
	_worn.draw_up()
	_box.draw_up()


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookStatus.new()
