class_name PortLinksPage
extends PortPage
## The four buttons of the cross and the link each of them calls in a fight (MenuLinkCross_Step, MenuLinkList_Collect).
## Then who stands where in it: cross takes a place up, cross at another one exchanges the two, End keeps it all (MenuLinkShape_Pressed). The leader's place is fixed.

const KNOWN := 0x6a3               # flags: + number of the link
const CROSS := 0x6b3             # eight flags for each button: the link on it, 0 = none
const LIST := 0x6d6                # four flags for each line of the list
const WAYS := ["Left", "Up", "Right", "Down"]  # the four buttons in the order of the flags

var field: PortField
var _about: Label  # explains the link
var _button := -1                  # its link is being chosen
var _links: Array = []  # numbers in the list, 0 = none
var _link := 0                     # its places are being chosen
var places: Array = []             # for each of the party the place, 0 to 3
var held := -1                     # the place that is taken up


## For the leader.
static func open(of: PortField) -> PortLinksPage:
	var p := PortLinksPage.new()
	p.field = of
	return p


## The link on button n, 0 = none.
static func on_button(state: PortState, n: int) -> int:
	return state.flag(CROSS + 8 * n, 7)


## The links that are known, in the order of the list.
static func known(state: PortState, keep_empty := false) -> Array:
	return range(10).map(func(i: int) -> int: return state.flag(LIST + 4 * i, 3)).filter(func(n: int) -> bool: return (keep_empty and n == 0) or (n > 0 and n <= 14 and state.flags[KNOWN + n]))


## Name of link n.
func _called(n: int) -> String:
	return PortBag.more(field.data).links.get(str(n), ["Link %d" % n, ""])[0] if n else said(field.data, "captions", 39, "None")


## List at the left, explanation at the right.
func _ready() -> void:
	list = Rows.new(11, 420, 20)
	list.has_pages = false
	_about = words("", 20)
	_about.custom_minimum_size = Vector2(380, 260)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(_about))
	ground(column([words(said(field.data, "captions", 36, "Link Settings"), 28, GOLD), both], 12))
	_fill()


## The four buttons are a cross: each direction goes straight to its own, from wherever the hand is (MenuLinkCross_FillMenu).
func act(what: String) -> void:
	var n := ["left", "up", "right", "down"].find(what)
	if above or _link or _button >= 0 or n < 0:
		super(what)
	elif n != list.at:
		noise(MOVE)
		list.move(n - list.at)
		_moved()
		if picture:
			picture.touched = true


## The lines of the step he is at: the four buttons, the links, or the places in the link. to: line of the cursor.
func _fill(to := 0) -> void:
	list.ring = _link == 0                               # the places stop at both ends (MenuLinkShape_FillMenu 003f86b0)
	if _link:
		var party := PortMenu.party_of(field.state)
		var rows := range(1, mini(party.size(), 4)).map(func(at: int) -> Array: return [PortMenu.name_of(field.data, party[places.find(at)]) if places.find(at) in range(party.size()) else "", "", true])
		list.fill(rows + ([[said(field.data, "captions", 40, "End"), "", true]] if held < 0 else []), to)
	elif _button < 0:
		list.fill(WAYS.map(func(w: String) -> Array: return [w, _called(on_button(field.state, WAYS.find(w))), true]), to)
	else:
		# Row zero maps to the separate Remove widget. Empty slots in the ten
		# collected entries are selectable even when nothing is assigned.
		var entries := known(field.state, true)
		_links = [0] + entries
		var rows := [[said(field.data, "captions", 38, "Remove"), "", on_button(field.state, _button) > 0]]
		for n: int in entries:
			rows.append([_called(n), "", true])
		list.fill(rows, to)
	_moved()


## The link that is spoken of.
func shown() -> int:
	return _link if _link else on_button(field.state, list.at) if _button < 0 else _links[list.at] if list.at > 0 else on_button(field.state, _button)


## Shows the link under the cursor big, with its line-up.
func _square() -> bool:
	var n := 0 if not _link and _button >= 0 and not _links[list.at] else shown()      # "Remove" has nothing to explain
	if _link or not n:
		if not _link:
			noise(REFUSE)
		return false
	var of: Array = PortBag.more(field.data).links.get(str(n), ["", ""])
	over(PortBigPage.open(of[0], of[1], "", n))
	return true


## Line n while the places are chosen: takes somebody up, exchanges two, or keeps it all and lays the link on the button.
func _place(n: int) -> void:
	var at := n + 1
	if held < 0 and n == list.texts.size() - 1:
		PortMore.store(field.state, field.data, _link, places)
		field.state.set_flag(CROSS + 8 * _button, 7, _link)
		_link = 0
		_left()
		return
	if held < 0:
		held = at
	else:
		var a := places.find(held)
		var b := places.find(at)
		if a != b and a >= 0 and b >= 0:
			places[a] = at
			places[b] = held
		held = -1
	_fill(n)


## The explanation follows the cursor.
func _moved() -> void:
	var n := shown()
	_about.text = PortBag.more(field.data).links.get(str(n), ["", ""])[1] if n else ""


## A button: choose its link; the hand begins at the one that lies on it, without one at the first of the list (MenuLinkList_Build). A link: choose who stands where. "Remove" clears the button at once.
func _chosen(n: int) -> void:
	if _link:
		_place(n)
	elif _button < 0:
		_button = n
		var all := known(field.state, true)
		_fill(all.find(on_button(field.state, n)) + 1 if on_button(field.state, n) else int(not all.is_empty()))
	else:
		if _links[n] == 0:
			field.state.set_flag(CROSS + 8 * _button, 7, 0)
			_left()
			return
		_link = _links[n]
		places = PortMore.places(field.state, field.data, _link)
		held = -1
		_fill(99)                                        # the hand begins at the end


## One step back: puts down who was taken up, then back to the list, to the buttons, out.
func _left() -> void:
	if _link:
		if held >= 0:
			held = -1
			_fill(list.at)
			return
		var was := _link
		_link = 0
		_fill(_links.find(was))
	elif _button < 0:
		close(null)
	else:
		var at := _button
		_button = -1
		_fill(at)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookLinks.new()
