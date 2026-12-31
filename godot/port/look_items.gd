class_name PortLookItems
extends PortLookMenu
## What the leader carries: tabs, a list on green paper, the important things on red (MenuItemList_WriteLine, MenuItems_Write).

const TABS := [0x68, 0x6a, 0x6c, 0x6e]      # all, what is used up, what is worn, the rest

enum { PLAIN, LISTED, CURSOR }                 # a tab: like the others; its things are listed; the cursor is on it

const ROLLS := [0x4e, 0x50, 0x4c]  # lines move for one more below, above; stand again (MenuItemList_Build)

var _list: Thing  # the paper with the lines
var _red := false  # the important things are up
var _frame: Thing  # caption and count
var _note: Thing  # explanation
var _tabs: Array = []  # the four signs above
var _stand: Array = [0, 0, 0, 0]  # how each stands: PLAIN, LISTED or CURSOR
var _signs: Array = []  # of L1 and R1


## The page as what it is.
func _p() -> PortItemsPage:
	return page as PortItemsPage


## Everything slides in; the tab in use stands out.
func _build() -> void:
	ground("Items")
	_frame = put(0x86, 0x80)
	_red = _p().tab == TABS.size()
	_list = put(0x46)
	for n: int in TABS:
		_tabs.append(put(n, 0x70))
	then(_tabs[_p().tab % TABS.size()], 0x7e)
	_stand[_p().tab % TABS.size()] = LISTED
	_note = put(0x84, 0x64)
	_signs = [put(0x204, 0x208), put(0x206, 0x20a)]


## Changes paper and tabs when the tab has changed, then writes the eight lines.
func _paint() -> void:
	var p := _p()
	var red := p.tab == TABS.size()
	if red != _red:
		_red = red
		if red:
			play(_list, 0x52)
		else:
			away(_list, 0x54)
			_list = put(0x46)
		for t: Thing in _tabs:
			play(t, 0x76 if red else 0x74)
	if not red:
		for i in _tabs.size():
			_set_tab(i, PLAIN if i != p.tab else CURSOR if p.list == p.tabs else LISTED)
	signs[_list] = [0x34, "select"]
	for i in 2:
		follow(_signs[i], _list, 0x32 + i)
		_signs[i].pieces_shown = p.list == p.things and not p.above
	for i in 3:
		_frame.part(1 + i).show(not red)
	say(_frame.part(1), "" if red else caption(20, "Items"))
	pair(_frame, 2, PortBag.places(p.field.state, data, p.field.state.leads, false), p.ROOM, 3)
	for i in 2:
		_frame.part(1 + i).colour(Thing.tone(0x80070c14))
	if red:
		_frame.part(2).number = []
	say(_list.part(0x31), caption(45 if red else 44, "Items"))
	if red:                                              # the longer caption would run under the sign
		_list.part(0x33).at.x = _list.part(0x31).at.x + wide(_list.part(0x31).text, _list.part(0x31).scale.x) + 14
	_list.part(0x34).show(not red)                       # Select sorts
	lines(_list, 3, 0x1e, p.things, ROLLS)
	var now := rolled(_list, p.things, ROLLS)
	if p.list == p.tabs:
		for i in _tabs.size():
			spots[i] = [_tabs[i], 2, false]
	for i in 9:
		var k := now[i]
		var e: Array = p._shown[k] if k >= 0 else []
		thing_icon(_list.part(0x15 + i), e[0] if e else 0)
		count(_list, 0xc + i, e[1] if e else -1, 2, 0 if e and p.things.texts[k][2] else DARK)
		_list.part(0x27 + i).show(not e.is_empty() and e[2])
	scroll(_list, 2, 3, 0xa, p.things.at, p._shown.size())
	say(_note.part(3), _told(p), 0, 0, LINE)


## A tab goes from how it stands to how it shall stand. Each movement begins where the cursor is on the tab, so a click
## of the mouse on another tab goes by way of that (MenuItemTab_Choose, MenuItemTab_Unchoose, MenuItemTab_Enter).
func _set_tab(i: int, how: int) -> void:
	if _stand[i] == how:
		return
	if _stand[i] != CURSOR:
		play(_tabs[i], 0x78)
	if how != CURSOR:
		play(_tabs[i], 0x7c if how == LISTED else 0x7a)
	_stand[i] = how


## The short words about the thing; that it cannot be used is seen by the dark line "Use", as in the original.
func _told(p: PortItemsPage) -> String:
	return PortPage.said(data, "things", p._shown[p.things.at][0]) if p._shown and p.list == p.things else p._about.text.strip_edges()


## Which of the four signs lies under the mouse, -1 = none.
func tab_under(point: Vector2) -> int:
	var at := from_middle(point)
	for i in _tabs.size():
		var t: Thing = _tabs[i]
		var p: Piece = t.part(2)
		if Rect2(_under_it([t, 2]), p.size * p.scale).has_point(at):
			return i
	return -1


## The list looks at no button while it moves (MenuItemList_Pressed; the tabs do).
func _waits_with(_what: String) -> bool:
	return (page as PortItemsPage).list == (page as PortItemsPage).things
