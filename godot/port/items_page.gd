class_name PortItemsPage
extends PortPage
## What the leader carries, eight lines, in four tabs and a list of its own for the important things (MenuItemList_Collect); using, reading, throwing away (MenuItemUse_Pressed).
## The tabs are a list of their own: left leads from the things to it, right or yes back. L1 and R1 change between the common and the important things.

const TABS := [["All", 28, [1, 2, 3, 4, 5, 6, 7, 8, 9]], ["Consumables", 29, [7]], ["Equipment", 30, [1, 2, 3]], ["Other", 31, [4, 5, 6, 8, 9]], ["Important", 45, [9]]]     # name, the game's explanation, kinds of things
const OTHER_HALF := 0x0f           # noise of L1 and R1
const ROOM := 100                  # so many different things fit, of the important ones 10
const ROOM_IMPORTANT := 10  # places for the important ones

var field: PortField
var tab := 0  # which of TABS; the last one = the important things
var things := Rows.new(8, 520, 20)       # the lines with things; `list` is this one or tabs
var tabs := Rows.new(4, 120, 20)         # the four tabs, chosen in the same way
var _tab_was := 0                  # the tab one comes back to from the important things
var _shown: Array = []             # a line for each place: [thing, how many, in use]
var _tabs := HBoxContainer.new()  # their names
var _about: Label  # explanation, and why a thing cannot be used
var _count: Label  # places taken and there


## Always the leader's things.
static func open(of: PortField) -> PortItemsPage:
	var p := PortItemsPage.new()
	p.field = of
	return p


## Tabs above, list at the left, explanation and count at the right.
func _ready() -> void:
	list = things
	tabs.visible = false                                 # the plain page shows them above
	add_child(tabs)
	tabs.fill(TABS.slice(0, 4).map(func(t: Array) -> Array: return [t[0], "", true]))
	_about = words("", 20)
	_about.custom_minimum_size = Vector2(360, 200)
	_count = words("", 18, GREY)
	_tabs.add_theme_constant_override("separation", 22)
	for t: Array in TABS:
		_tabs.add_child(words(t[0], 20))
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(things))
	both.add_child(box(column([_about, _count])))
	ground(column([words(said(field.data, "captions", 20, "Items"), 28, GOLD), _tabs, both, words("Left: tabs   %s: important items" % PortControls.called("LR", PortPad.by_pad), 16, GREY)], 12))
	_fill()


## The things of the tab. A line is pale when the thing can neither be used now nor thrown away. The last tab holds only what belongs to the story, the others all but that.
func _fill() -> void:
	var who := field.state.leads
	var important := tab == TABS.size() - 1
	_shown = PortBag.entries(field.state, field.data, who).filter(func(e: Array) -> bool:
		var t := PortBag.thing(field.data, e[0])
		return t and int(t.kind) in TABS[tab][2] and int(t.bits) & 1 == int(important))
	things.fill(_shown.map(func(e: Array) -> Array: return [PortBag.thing(field.data, e[0]).name, ("E   " if e[2] else "") + str(e[1]), can_drop(e) or PortUse.can(field.state, field.data, e[0], field.fight != null)]))
	_count.text = "%s  %d / %d" % [said(field.data, "captions", 46, "Total"), PortBag.places(field.state, field.data, who, important), ROOM_IMPORTANT if important else ROOM]
	for i in TABS.size():
		(_tabs.get_child(i) as Label).add_theme_color_override("font_color", GOLD if i == tab else GREY)
	_moved()


## Not what is worn, nor what the thing's own mark forbids.
func can_drop(e: Array) -> bool:
	return int(PortBag.thing(field.data, e[0]).bits) & 0x80 != 0 and not e[2] and field.state.vars[PortUse.ONLY] in [0, e[0]]


## The explanation follows the cursor; a tab and an empty one explain themselves. The things follow the tab at once (MenuItems_TabMoved).
func _moved() -> void:
	if list == tabs and tab != tabs.at:
		tab = tabs.at
		things.at = 0
		things.first = 0
		_fill()
		return
	_about.text = said(field.data, "things", _shown[things.at][0]) + "\n\n" + PortUse.why_not(field.state, field.data, _shown[things.at][0], field.fight != null) if _shown and list == things else said(field.data, "captions", TABS[tab][1]) if tab < TABS.size() - 1 else ""


## Left from the things to the tabs, right back. The important things have no tabs. Right from the things does nothing (MenuItemList_Pressed 00406720).
func _sideways(by: int) -> void:
	if again:                                            # only a new press counts (MenuItemList_Pressed, MenuItemTab_Pressed)
		return
	if by < 0 and list == things and tab < tabs.shown:
		noise(MOVE)
		_go_to(tabs)
	elif by > 0 and list == tabs:
		noise(MOVE)
		_go_to(things)


## This list has the cursor from now on.
func _go_to(which: Rows) -> void:
	list = which
	tabs.at = mini(tab, tabs.shown - 1)
	things.lit = list == things
	things.draw_up()
	_moved()
	if picture:
		picture.touched = true


## On the tabs only up, down, right, yes and back count (MenuItemTab_Pressed 00405890).
func act(what: String) -> void:
	if above or list != tabs or not what in ["L1", "R1", "page up", "page down", "square", "select"]:
		super(what)


## L1 and R1: from the common things to the important ones and back to the tab that was there before. The cursor is in the list then.
func _turned(_by: int) -> bool:
	if tab < tabs.shown:
		_tab_was = tab
		tab = tabs.shown
	else:
		tab = _tab_was
	noise(OTHER_HALF)
	_from_first()
	return true


## The tab with this number, straight away; a click on it does it.
func show_tab(n: int) -> void:
	tab = n
	_from_first()


## The things of the tab from its first line, with the cursor in them.
func _from_first() -> void:
	things.at = 0
	things.first = 0
	_fill()
	_go_to(things)


## A click on one of the four signs shows that tab. Any other click means the things, wherever the cursor is.
func _input(e: InputEvent) -> void:
	if not above and list == tabs and e is InputEventMouseButton and e.pressed:
		_go_to(things)
		if picture:
			picture.paint()
	if not above and picture and e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var n := (picture as PortLookItems).tab_under(e.position)
		if n >= 0 and tab < tabs.shown:
			get_viewport().set_input_as_handled()
			noise(CHOOSE)
			show_tab(n)
			return
	super(e)


## Shows the thing big; without one it is refused.
func _square() -> bool:
	if list == tabs:
		return false
	if not _shown:
		noise(REFUSE)
	else:
		var n: int = _shown[things.at][0]
		over(PortBigPage.open(PortBag.thing(field.data, n).name, PortBag.more(field.data).said.get(str(n), said(field.data, "things", n)), PortMore.picture_of(field.data, n)))
	return not _shown.is_empty()


## The important things are never sorted.
func _sorted() -> bool:
	if list == tabs or tab == TABS.size() - 1 or not PortMore.sort(field.state, field.data, field.state.leads):
		return false
	_fill()
	return true


## Asks "use or read" or "discard", with the hand at the first; what is not possible is pale. The box stands until something is done or circle closes it (MenuItemUse_Build 00408170, MenuItemUse_Step 004076c0).
func _chosen(n: int) -> void:
	if list == tabs:
		_go_to(things)
		return
	var e: Array = _shown[n]
	var item: int = e[0]
	var may := PortUse.can(field.state, field.data, item, field.fight != null)
	var answers := [[said(field.data, "captions", 23, "Read") if PortUse.readable(field.data, item) else said(field.data, "captions", 21, "Use"), "", may], [said(field.data, "captions", 22, "Discard"), "", can_drop(e)]]
	var box_of := PortQuestion.ask(PortBag.thing(field.data, item).name, answers, 0, "use")
	box_of.stays = func(answer: int) -> void: _do(box_of, answer == 0, item, e[1], e[3])
	over(box_of)


## Does what was chosen, over the box: opens the book, asks for whom, or how many to throw away, also of a single piece (MenuItemUse_Pressed 00407bf0). Whoever goes back from there, or has read, is at the box again.
func _do(box_of: PortQuestion, uses: bool, item: int, have: int, place: int) -> void:
	if uses and PortUse.readable(field.data, item):
		box_of.over(PortReadPage.open(PortBag.thing(field.data, item).name, PortBag.more(field.data).books.get(str(item), [])))
	elif uses:
		box_of.over(PortWhomPage.open(field, item), func(used: Variant) -> void:
			if used:
				_done(box_of))
	else:
		var many := PortHowMany.ask(said(field.data, "captions", 22, "Discard"), have, Callable(), "menu", line_height())
		many.sure = func() -> PortQuestion: return PortQuestion.ask(said(field.data, "captions", 24, "Really?"), [said(field.data, "captions", 25, "Sure"), said(field.data, "captions", 26, "Naw")], 1, "menu", true)
		box_of.over(many, func(n: int) -> void:
			if n > 0:
				field.people.days.lose(field.state.leads, item, n, place)
				_done(box_of))


## The box goes, and the list is written anew.
func _done(box_of: PortQuestion) -> void:
	box_of.close(null)
	_fill()


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookItems.new()
