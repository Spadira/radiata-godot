class_name PortLookFight
extends PortLook
## The menu in a fight as the game draws it: the picture grows dark behind the bars, dark paper with the list at the right, what is said of the line at the lower left.
## BattleMenuHint, PeopleList_Build and _Draw, CommandList_Build and _Write, BattleItems_Open and _Write, CommandHelp_Build, BattleMenuFrame_Write (window 21).

const SHADE := 0x1a                # moving picture of the dark sheet
# how it is built (2 further on how it comes, 4 how it goes), its caption, first line of text, first bright line, first number, places of the two arrows
const PEOPLE := [0x3e, 2, 9, 4, 0, 0]
const COMMANDS := [0x32, 0x14, 2, 0xb, 0, 0x16]  # the same for the commands
const THINGS := [0x24, 0x1d, 2, 0xb, 0x14, 0x1f]  # and for the things
const GOES := {PEOPLE: 0x36, COMMANDS: 0x36, THINGS: 0x28}      # the movement each goes away with (PeopleList_Leave 203ec510, CommandList_Leave, BattleItems_Leave)
const ROLLS := {COMMANDS: [0x3a, 0x3c, 0x38], THINGS: [0x2c, 0x2e, 0x2a]}  # lines move for one more below, above; stand again (CommandList_Build, BattleItems_Open)
const NOTE := [0xbe, 0xc0, 0xc2]  # what is said of a line: built, comes, goes
const ARROWS := [0x5a, 0x5c]  # up and down
const ENEMY := 0x8028416e  # colour of an enemy's name
const PAPER := 270.0                # as broad as what is said may be; the texts bring their own lines
const CHOSEN := 0xd0               # the frame of the face blinks
const FRAMES := 0xd                # first of them in the bars of the party

var _shade: Thing  # lies behind the bars
var _list: Thing  # the paper
var _how: Array = []  # PEOPLE, COMMANDS or THINGS
var _blinks := false               # the faces of those who get the command: from "To whom" on, until circle leads back from "On who?" (BattleMenu_StepToWhom 203e8750, BattleMenu_StepAboutWhom 203e82f0)
var _for := -1                     # step of the menu that is drawn
var _note: Thing                   # the paper with the explanation, null = away
var _arrows: Array = [null, null]  # null = nothing more that way
var leaving: Array[Thing] = []      # strips with a name that slide out while the menu stands; nothing else moves the sheet of the bars then
var _going := false                # the menu is closed, only the picture still slides out


## Pictures of the menus and of fights are both there.
static func have() -> bool:
	return PortLook.have() and FileAccess.file_exists(data.path_join("flat/fight.json"))


## The file under data/flat with its pictures.
func _own() -> String:
	return "fight"


## The page it draws, with its own type.
func _menu() -> PortFightMenu:
	return page as PortFightMenu


## The bars of the fight; the menu lays its dark sheet and the blinking frames among them.
func _show() -> PortFightShow:
	return _menu().field.fight_show


## Lays the dark sheet behind the bars; flat.gd spreads it over the whole window. BattleMenuHint.
func _build() -> void:
	no_streak = true                                     # BattleMenuFrame_Build makes none
	if _show():                                          # behind the bars, which stay bright
		_shade = _show().flat.make(SHADE)


## Another paper when another thing is asked; then the lines: enemies red, what cannot be chosen dark, numbers at the right.
func _paint() -> void:
	var m := _menu()
	if m.step != _for:
		_blinks = m.step == PortFightMenu.WHICH_COMMAND and _for != PortFightMenu.ABOUT_WHOM or m.step == PortFightMenu.ABOUT_WHOM and _blinks
		_for = m.step
		if _list:
			away(_list, GOES[_how])
		_how = COMMANDS if m.step == PortFightMenu.WHICH_COMMAND else THINGS if m.step == PortFightMenu.WHICH_THING else PEOPLE
		_list = put(_how[0])
		say(_list.part(_how[1]), m.asks)
		_frames(_blinks)
		for i in 2:
			if _arrows[i]:
				_along.erase(_arrows[i])
				leave(_arrows[i])
				_arrows[i] = null
	var rows := m.list
	var now := rolled(_list, rows, ROLLS.get(_how, []))
	for i in rows.shown + 1 if _how != PEOPLE else 5:
		var k := now[i] if i < now.size() else -1
		var there_is := k >= 0
		var can: bool = there_is and rows.texts[k][2]
		var tone := DARK if there_is and not can else ENEMY if there_is and m.is_enemy(k) else 0
		say(_list.part(_how[2] + i), str(rows.texts[k][0]) if there_is else "", tone)
		if i < rows.shown and rows.first + i < rows.texts.size():
			spots[rows.first + i] = [_list, _how[3] + i]
		if _how[4]:
			var p := _list.part(_how[4] + i)
			p.number = PortFlat.digits(mini(int(rows.texts[k][1]), 99), 2) if there_is else []
			p.tint = Thing.tone(tone) if tone else Color(0, 0, 0, 0)
	if _how[5]:
		_arrow(0, rows.first > 0)
		_arrow(1, rows.first + rows.shown < rows.texts.size())
	_cost(int(rows.texts[rows.at][1]) if m.step == PortFightMenu.WHICH_COMMAND and rows.texts else -1)
	var about := m.said_of_line()
	if about and not _note:
		_note = put(NOTE[0], NOTE[1])
	elif not about and _note:
		leave(_note, NOTE[2])
		_note = null
	if _note:
		say(_note.part(2), "\n".join(Array(about.split("\n")).map(func(l: String) -> String: return broken(_note.part(2), l, PAPER))), 0, 0, LINE)


## Shows or takes away the arrow above (0) or below (1) the list: there are more lines.
func _arrow(i: int, on: bool) -> void:
	if on and not _arrows[i]:
		_arrows[i] = put(ARROWS[i], ARROWS[i])
		follow(_arrows[i], _list, _how[5] + i)
	elif not on and _arrows[i]:
		_along.erase(_arrows[i])
		leave(_arrows[i])
		_arrows[i] = null


## At a command the hand is a label with its price.
func _cost(price: int) -> void:
	for n in [1, 4]:
		hand.part(n).show(price >= 0 and n == 1)
	hand.part(5).show(price < 0)
	for n: int in [2, 3]:
		hand.part(n).number = PortFlat.digits(price, 2) if price >= 0 else []


## The faces of those who will get the command.
func _frames(on: bool) -> void:
	if not _show():
		return
	for b: PortFightShow.Bar in _show()._bars:
		if not b.usual.has("row"):
			continue
		var p := b.thing.part(FRAMES + int(b.usual.row))
		var this_one := on and (_menu().to == null or b.who.actor == _menu().to)
		p.show(this_one)
		p.colour(Color(p.colours[0], 0))
		if b.thing.has_meta("chosen"):
			b.thing.stop(b.thing.get_meta("chosen"))
			b.thing.remove_meta("chosen")
	if on:
		for b: PortFightShow.Bar in _show()._bars:
			if b.usual.has("row"):
				b.thing.set_meta("chosen", b.thing.begin(CHOSEN))
				break


## The fight stands while the menu is open, but its bars go on, and what the menu has laid among them (BattleMenu_HoldScreen).
func step() -> void:
	super.step()
	if _going or not _show():
		return
	# Party rows share window 0x15. Each window advances once, each badge separately.
	var advanced := {}
	for b: PortFightShow.Bar in _show()._bars:
		if not advanced.has(b.thing):
			b.thing.step()
			advanced[b.thing] = true
		if b.badge:
			b.badge.step()
	var name_of := _show().called                        # a name whose time runs goes here, too (ActionName_Update 203eaa20)
	if name_of:
		name_of.thing.step()
		if name_of.step():
			leaving.append(name_of.thing)
			_show().called = null
	for t in leaving.duplicate() as Array[Thing]:
		t.step()
		if not t.runs:
			_show().flat.leave(t)
			leaving.erase(t)
	_show().flat.queue_redraw()


## The menu is closed: the paper slides out while the fight goes on.
func go_off() -> void:
	_going = true
	_frames(false)
	if _shade:
		_show().flat.leave(_shade)
	hand.pieces_shown = false
	bar.pieces_shown = false
	for a: Thing in _arrows:
		if a:
			leave(a)
	_along.clear()
	if _list:
		leave(_list, GOES[_how])
	if _note:
		leave(_note, NOTE[2])
	var layer := CanvasLayer.new()
	layer.layer = 1
	_menu().field.add_child(layer)
	reparent(layer, false)
	page = null


## As the others; after the menu is closed it goes on until the paper has slid out, then takes the page away.
func _process(delta: float) -> void:
	if not _going:
		super._process(delta)
		return
	_rest = minf(_rest + delta * 60, 6)
	while _rest >= 1:
		_rest -= 1
		super.step()
	show_between(_rest)
	if not things.any(func(t: Thing) -> bool: return t.leaves):
		get_parent().queue_free()


## The list looks at no button while it moves (PeopleList_ReadPad, CommandList_ReadPad, BattleItems_ReadPad).
func _waits_with(_what: String) -> bool:
	return true
