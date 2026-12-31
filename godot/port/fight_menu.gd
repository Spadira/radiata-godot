class_name PortFightMenu
extends PortPage
## The menu in a fight: a command for the companions, or a thing to use. The fight stands while it is open.
## BattleMenu_StepToWhom, _StepCommand, _StepAboutWhom, _StepItemList and _StepItemWhom of the game, PeopleList_Fill and CommandList_Fill for what the lists show.

const LEARNED := 0x3b6             # flag: and the number of the command
const COMMANDS := 0x13f            # flag: there are commands at all
const NO_THINGS := [0x1b9, 0x1ba]  # with one of these flags the menu has no things
const FOR_ONE := [1, 8]            # numbers of the commands for one companion, first and last
const FOR_ALL := [9, 30]           # and of those for all
const TURNS := 0xf                 # noise: it opens, goes over to the things, or L1 closes it (BattleSound_Slot17)
const ONLY := 68                   # variable: the only thing that can be used
const LAST := 88                   # variable: the thing chosen last; the hand begins there
enum {TO_WHOM, WHICH_COMMAND, ABOUT_WHOM, WHICH_THING, USE_ON} # the five pages

static var _words: Array = []      # the menu's own words, read once
static var _names := {}            # number of a command -> what said_of gives

var field: PortField  # the game
var fight: PortFight  # it is opened in
var me: PortFighter                # the one the player leads: he orders and uses
var step := TO_WHOM                # the page that is open
var command := 0                   # chosen on the page before
var to: PortFighter                # null = all
var thing := 0                     # chosen on the page before
var asks := ""                      # the caption of the list
var _of_line: Array = []           # what each line stands for
var _title: Label  # caption
var _about: Label  # what is said of the line
var _gauge: Label  # volty


## Whether the menu opens now: nothing is in the way, and it has a page.
static func may_open(of: PortField) -> bool:
	return is_free(of) and has_page(of)


## There is something to order or to use. Without it the button does nothing at all.
static func has_page(of: PortField) -> bool:
	return of.fight != null and of.fight.led != null and (_has_commands(of) or _has_things(of))


## BattleMenu_MayOpen: the one the player leads stands or walks, leads no link (he may be a member of one), and neither a volty attack nor a thing is at work. If not, the button makes the noise for no.
static func is_free(of: PortField) -> bool:
	var f := of.fight
	if not f or not f.led or of.showing or f.blast or f.thing or f.still > 1:
		return false
	var a := f.led.actor as PortFighter
	return a.shown and not a.defeated and not f.links.leads(a) and not f.end.runs(f.led) and a.state() in [1, 2] and not f.forbidden & 0x200


## The menu has the page of commands: the one the player leads is the leader of his side, and the story has reached the lesson about commands.
static func _has_commands(of: PortField) -> bool:
	return of.fight.led.leads and of.state.flags[COMMANDS] != 0


## The menu has the page of things: no flag of the story has closed it. An ailment does not close it, the lines are dark then (_may_use).
static func _has_things(of: PortField) -> bool:
	return NO_THINGS.all(func(n: int) -> bool: return of.state.flags[n] == 0)


## His ailment lets him use things (BattleMenu_MayUseItems).
func _may_use() -> bool:
	return me.effects.lets(PortEffects.LETS_USE)


## Makes the menu for the running fight; the field shows it. Whether it may open is asked before (may_open).
static func open(of: PortField) -> PortFightMenu:
	var m := PortFightMenu.new()
	m.field = of
	m.fight = of.fight
	m.me = of.fight.led.actor
	m.layer = 20
	return m


## One of the menu's own words (line n of the texts in battle/rewards.json), or `plain` where the data has none.
static func word(data: String, n: int, plain: String) -> String:
	if not _words:
		var all: Variant = PortKnown.json(data.path_join("battle/rewards.json"))
		_words = all.get("words", [""]) if all is Dictionary else [""]
	return _words[n] if n < _words.size() and _words[n] else plain


## [name, what the pause menu says of it, what a fight says of it] (tools/export_command_names.py)
static func said_of(data: String, n: int) -> Array:
	if not _names:
		var path := data.path_join("battle/command_names.json")
		var all: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		_names = all if all is Dictionary else {none = []}
		path = data.path_join("battle/command_notes.json")     # what a fight says of it is shorter (tools/export_command_notes.py)
		all = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		if all is Dictionary:
			for k: String in all:
				if _names.has(k):
					_names[k].append(all[k])
	return _names.get(str(n), ["Command %d" % n, ""])


## Builds the plain picture (seen only without the exported one) and opens the first page: people if there are commands, else things.
func _ready() -> void:
	list = Rows.new(8, 360, 22)
	_title = words("", 24, GOLD)
	_about = words("", 18)
	_about.custom_minimum_size = Vector2(320, 150)
	_gauge = words("", 18, GOLD)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 16)
	both.add_child(box(column([_title, list])))
	both.add_child(box(column([_gauge, _about])))
	ground(both, 0.25)
	_go(TO_WHOM if _has_commands(field) else WHICH_THING)
	noise(TURNS)


## Turns to one of the five pages and fills its lines; `_of_line` says what each line stands for. BattleMenu_StepToWhom and its sisters.
func _go(where: int) -> void:
	step = where
	var rows := []
	var at := 0
	_of_line = []
	if step in [WHICH_COMMAND, WHICH_THING]:             # a name that still stands goes when the list of commands or things is made (BattleMenu_StepCommand 203e8480, BattleMenu_StepItemList 203e7e90)
		_call("")
	match step:
		TO_WHOM:
			asks = word(field.data, 0, "Order who?")
			for f in _friends():
				if f.actor != me:
					_line(rows, f.actor, _name(f), _hp(f), _up(f) and _may_order())
			_line(rows, null, word(field.data, 12, "ALL"), "", _known(FOR_ALL).size() > 0 and _may_order())
		WHICH_COMMAND:
			asks = word(field.data, 1, "Which command?")
			for n: int in _known(FOR_ONE if to else FOR_ALL):
				_line(rows, n, said_of(field.data, n)[0], str(_price(n)), _can_pay(n))
		ABOUT_WHOM:
			asks = word(field.data, 2, "On who?")
			for f in _friends():
				if command != PortOrders.BACKUP or f.actor != to:
					_line(rows, f.actor, _name(f), _hp(f), _up(f) and _may_order())
		WHICH_THING:
			asks = word(field.data, 3, "Which item?")
			at = maxi(_things().find(field.state.vars[LAST]), 0)
			for n: int in _things():
				_line(rows, n, fight.data.thing(n).get("name", "?"), str(field.state.things[field.state.leads][n]), PortFightThing.possible(fight.data.thing(n)) and _may_use() and field.state.vars[ONLY] in [0, n])
		USE_ON:
			asks = word(field.data, 4, "Use on who?")
			var back := PortFightThing.brings_back(fight.data.thing(thing))
			for f in _friends():                         # it is for those who are not in the fight any more
				_line(rows, f.actor, _name(f), _hp(f), not f.actor.shown if back else _up(f))
			if me.target and not back:
				for f in fight.fighters:
					if f.actor == me.target and f.actor.shown and f.side != fight.led.side:
						_line(rows, f.actor, _name(f), "", true)
						if PortFightThing.whom(fight.data.thing(thing)) == PortFightThing.FIGHTER:
							at = rows.size() - 1         # what is thrown is meant for him
	_title.text = asks
	list.first = 0
	list.has_pages = step in [WHICH_COMMAND, WHICH_THING]      # the lists of people have none (PeopleList_ReadPad)
	list.fill(rows, at)
	_moved()


## Adds one line: what it stands for, the text at the left, that at the right, and whether it can be chosen.
func _line(rows: Array, stands_for: Variant, text: String, right: String, can: bool) -> void:
	_of_line.append(stands_for)
	rows.append([text, right, can])


## Those of the party in this fight who are to be seen, and the defeated, who may be gone already (PeopleList_Fill: the rows of the bars, with the one who is led).
func _friends() -> Array:
	return fight.of_party().filter(func(f: PortFight.Fighter) -> bool: return f.actor.shown or not _up(f))


## The defeated stay in the list, but cannot be chosen.
static func _up(f: PortFight.Fighter) -> bool:
	return not (f.actor as PortFighter).defeated


## BattleMenu_MayCommand
func _may_order() -> bool:
	return me.orders.can_command(_everybody())


## His name for a line of the list; the table of people is asked when his record has none.
func _name(f: PortFight.Fighter) -> String:
	return PortMenu.name_of(field.data, f.id) if not f.values.record.get("name") else f.values.record["name"]


## "HP / most HP" for the right side of a line.
func _hp(f: PortFight.Fighter) -> String:
	return "%d / %d" % [int(f.values.record["hp"]), f.values.most_hp()]


## The commands learned so far among the numbers from among[0] to among[1].
func _known(among: Array) -> Array:
	return range(among[0], among[1] + 1).filter(func(n: int) -> bool: return field.state.flags[LEARNED + n] != 0)


## What a command takes from the Volty gauge (0 to 100), before worn things make it cheaper.
func _price(n: int) -> int:
	return int(PortOrders.info(n)["cost"])


## All fighters as actors; the rules of commands ask for them.
func _everybody() -> Array:
	return fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)


## BattleMenu_CanPay: by the price that is shown; worn things that make it cheaper count only when it is given.
func _can_pay(n: int) -> bool:
	return me.orders.can_command(_everybody()) and me.gauge >= _price(n)


## Numbers of the things in the leader's bag that can be used in fights at all (bit 2 of its `bits`, worth 4).
func _things() -> Array:
	return field.state.things.get(field.state.leads, {}).keys().filter(func(n: int) -> bool: return int(fight.data.thing(n).get("bits", 0)) >> 1 & 2 != 0)


## The hand has moved: gauge and explanation follow. Only for the plain picture; the drawn one asks for itself.
func _moved() -> void:
	_gauge.text = "Volty  %d" % int(me.gauge)
	_about.text = said_of_line()


## What is said of the command or thing the hand is at.
func said_of_line() -> String:
	if not _of_line or not step in [WHICH_COMMAND, WHICH_THING]:
		return ""
	return said_of(field.data, _of_line[list.at])[-1] if step == WHICH_COMMAND else said(field.data, "things", _of_line[list.at]).strip_edges()


## Is it an enemy that line stands for? His name is red. Only the page "Use on who?" has one, the target.
func is_enemy(line: int) -> bool:
	return step == USE_ON and not _friends().any(func(f: PortFight.Fighter) -> bool: return f.actor == _of_line[line])


## The menu as the game draws it, if its pictures are exported; else null, and the plain list stays.
func _picture() -> PortLook:
	return PortLookFight.new() if PortLookFight.have() else null


## The name of what is used or ordered, on its strip; "" = none.
func _call(text: String, ends := false) -> void:
	var show := field.fight_show
	if not show or not show.flat.there():
		return
	if show.called and (text or not ends):
		if picture is PortLookFight:
			(picture as PortLookFight).leaving.append(show.called.thing)
		show.called.leave()
		show.called = null
	if text:
		show.called = PortActionName.open(show.flat, text)
	if ends and show.called:
		show.called.run_out()


## The drawn menu slides out by itself while the fight goes on already. answer: what was chosen, null = nothing.
func close(answer: Variant) -> void:
	if picture is PortLookFight:
		(picture as PortLookFight).go_off()
		picture = null
	super.close(answer)


## L1 changes from the people to the things, or closes the menu if there are none; at the things it closes the menu.
func _turned(by: int) -> bool:
	if by < 0 and step in [TO_WHOM, WHICH_THING]:
		noise(TURNS)
		if field.fight_show and field.fight_show.called and field.fight_show.called.endless():      # one whose three seconds run keeps them (BattleMenu_StepToWhom 203e8750)
			_call("")
	if by < 0 and step == TO_WHOM and _has_things(field):
		_go(WHICH_THING)
	elif by < 0 and step in [TO_WHOM, WHICH_THING]:
		close(null)
	return true


## L1 counts from the first picture on, also while a list slides in or its hand is on the way: the page takes the fresh buttons over in every picture, and its step looks at L1 before it looks at the list (StatusPage_Update 203e9630, BattleMenu_StepToWhom 203e8750, BattleMenu_StepItemList 203e7e90). All other buttons are the list's own.
func _deaf_to(what: String) -> bool:
	return what != "L1" and super(what)


## Circle: one page back. From the first page it closes; things lead back to the people if there are commands.
func _left() -> void:
	match step:
		WHICH_COMMAND:
			_go(TO_WHOM)
		ABOUT_WHOM:
			_go(WHICH_COMMAND)
		USE_ON:
			_go(WHICH_THING)
		_:
			if step == WHICH_THING and _has_commands(field):
				_go(TO_WHOM)
			else:
				close(null)


## Going back from the things to the people sounds like L1 (BattleMenu_StepItemList 203e7e90).
func _noise_of_no() -> int:
	return TURNS if step == WHICH_THING and _has_commands(field) else BACK


## A line was chosen: on to the next page, or the command is given or the thing used.
func _chosen(n: int) -> void:
	var it: Variant = _of_line[n]
	match step:
		TO_WHOM:
			to = it
			_go(WHICH_COMMAND)
		WHICH_COMMAND:
			command = it
			_call(said_of(field.data, command)[0])
			if PortOrders.asks_whom(command):
				_go(ABOUT_WHOM)
			else:
				_give(null)
		ABOUT_WHOM:
			_give(it)
		WHICH_THING:
			thing = it
			field.state.vars[LAST] = thing
			_call(fight.data.thing(thing).get("name", ""))
			if PortFightThing.whom(fight.data.thing(thing)) in [PortFightThing.FRIEND, PortFightThing.FIGHTER]:
				_go(USE_ON)
			else:
				_use(null)
		USE_ON:
			_use(it)


## Orders the command `command` to `to` (null = all) about `whom`, and closes. PortOrders decides whether it is still possible.
func _give(whom: PortFighter) -> void:
	_call("", true)
	var given := me.orders.start(command, to, whom, _everybody())
	print("command %s: %s" % [said_of(field.data, command)[0], "given" if given else "not now"])
	close(command)


## Uses `thing` on `on` (null = nobody asked for) and takes it out of the bag, then closes.
func _use(on: PortFighter) -> void:
	_call("", true)
	fight.thing = PortFightThing.open(fight, thing, me, on)
	if fight.thing:
		fight.thing.used_up = take_out.bind(field.state, fight.data, thing)
	print("%s: %s" % [fight.data.thing(thing).get("name", "?"), "used" if fight.thing else "not now"])
	close(thing)


## What is used up by it leaves the bag.
static func take_out(state: PortState, data: PortFightData, n: int) -> void:
	if int(data.thing(n).bits) & 0x40 == 0:
		return
	var has: Dictionary = state.things[state.leads]
	has[n] = int(has[n]) - 1
	if has[n] <= 0:
		has.erase(n)
		state.marks.get(state.leads, {}).erase(n)
