class_name PortFriendsPage
extends PortPage
## The book of friends (window 22, FriendBook_Collect): everybody who has a group; the name once Jack has won them over, also when they have left again.
## L1 and R1 change the order.

var field: PortField  # whose friends
const NEW := 1                     # value 48 of a person: 0 not won over, 1 new in the book, 2 seen there
const SEEN := 2
const OTHER := 0x0f                # noise of another order and of another friend

const DARK := 20.0                 # rounds the picture takes to grow dark behind it, and bright before it (FriendBook_IsLoading 003abce0)
const EXTRA := 0                   # stands for nobody: the line of the picture
const SEEN_ALL := 0x128f            # flag: that picture was looked at

var opened := false                # the page of one friend is shown over the list
var _all: Array = []  # persons in the order shown
var people := 0                     # how many the book has
var friends := 0  # and how many of them are won over
var _by_group := true  # sorted by group, as the book begins, else by name
var _about: Label  # tells about one
var _count: Label  # friends of all


## For this game.
static func open(of: PortField) -> PortFriendsPage:
	var p := PortFriendsPage.new()
	p.field = of
	return p


## List at the left, who it is at the right.
func _ready() -> void:
	list = Rows.new(10, 420, 20)
	_about = words("", 18)
	_about.custom_minimum_size = Vector2(420, 330)
	_count = words("", 18, GREY)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(_about))
	ground(column([words(said(field.data, "captions", 47, "Friends"), 28, GOLD), both, _count], 12))
	_fill()


## Has Jack won this person over? Value 0d would only tell who can be called now.
func _friend(who: int) -> bool:
	return who != EXTRA and PortRecords.value(field.state, field.data, who, 0x48) != 0


## Won over, and his page has not been looked at since; the same for the picture.
func is_new(who: int) -> bool:
	if who == EXTRA:
		return field.state.flag(SEEN_ALL) == 0
	return PortRecords.value(field.state, field.data, who, 0x48) == NEW


## The friend whose page is left is no longer new (FriendBook_NoLongerNew).
func _seen() -> void:
	if is_new(_all[list.at]):
		PortRecords.set_value(field.state, field.data, _all[list.at], 0x48, SEEN)


## Everybody with a group, in the order chosen, the hand on the line where it is (FriendBook_Pressed); five question marks for who is no friend yet. When all are friends the picture has a line above them (FriendBook_Collect, FriendBook_Sort).
func _fill() -> void:
	_all = range(1, PortRecords.PEOPLE).filter(func(who: int) -> bool: return PortRecords.value(field.state, field.data, who, 0x14) != 0)
	var order: Dictionary = PortKnown.json(field.data.path_join("scripts/friends_order.json"))      # FriendBook_Sort: a fixed order, or group and place in it
	var key := func(who: int) -> Array:
		var o: Array = order.get(str(who), [0, 0])
		return [PortRecords.value(field.state, field.data, who, 0x14), o[1], who] if _by_group else [o[0], who] if order else [PortMenu.name_of(field.data, who), who]
	var places := {}                                     # worked out once for each: a sort asks some two thousand times
	for who: int in _all:
		places[who] = key.call(who)
	_all.sort_custom(func(a: int, b: int) -> bool: return places[a] < places[b])
	people = _all.size()
	friends = _all.filter(_friend).size()
	if people and friends == people:
		_all.push_front(EXTRA)
	list.fill(_all.map(func(who: int) -> Array: return [said(field.data, "captions", 53, "Extra") if who == EXTRA else PortMenu.name_of(field.data, who) if _friend(who) else "?????", "", who == EXTRA or _friend(who)]), list.at)
	_count.text = "%d / %d     %s     %s: other order" % [friends, people, said(field.data, "captions", 52 if _by_group else 51, ""), PortControls.called("LR", PortPad.by_pad)]
	_moved()


## His number in the book; the line of the picture does not count (FriendBook_ShownNumber).
func number() -> int:
	return list.at + int(_all[0] != EXTRA)


## With one friend open up and down go to the friend before and the next one, round at the ends. Each takes a press of its own, and none counts before the large picture of the last one is there (FriendCard_ReadPad 003aa090).
func act(what: String) -> void:
	if not opened or above or what == "no":
		super(what)
		return
	if not what in ["up", "down"] or friends < 2 or again or picture and not (picture as PortLookFriends).card_there():
		return
	_seen()
	var by := -1 if what == "up" else 1
	list.move(by)
	while not _friend(_all[list.at]):
		list.move(by)
	noise(OTHER)
	_moved()


## L1 and R1: the other order. Left and right do nothing here (FriendBook_Pressed).
func _turned(_by: int) -> bool:
	noise(OTHER)
	_by_group = not _by_group
	_fill()
	return true


## Opens the friend, or the picture; only where the game's own drawing is there to show it.
func _chosen(n: int) -> void:
	if _all[n] == EXTRA:
		over(PortFriendsPicture.new(), func(_a: Variant) -> void: field.state.set_flag(SEEN_ALL, 0, 1))
		return
	opened = picture != null


## It grows dark before it is gone (FriendsBook_Step 003f7190).
func close(answer: Variant) -> void:
	if _is_dark:
		super(answer)
	else:
		if picture and not _goes:
			(picture as PortLookFriends).slide_out()
		_grow_dark_first(answer, DARK)


## From the open friend to the list, from there out.
func _left() -> void:
	if opened:
		_seen()
		opened = false
	else:
		close(null)


## Race, gender and a few words about the one under the cursor, if he is a friend.
func _moved() -> void:
	var who: int = _all[list.at] if _all else 0
	var t: Array = PortBag.more(field.data).whom.get(str(who), []) if who and _friend(who) else []
	_about.text = "%s\n%s: %s\n%s: %s\n\n%s" % [PortMenu.name_of(field.data, who), said(field.data, "captions", 49, "Race"), t[0], said(field.data, "captions", 50, "Gender"), t[1], t[2]] if t else ""


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookFriends.new()
