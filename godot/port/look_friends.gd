class_name PortLookFriends
extends PortLook
## The book of friends (FriendBook_WriteList, FriendPortrait_Write, FriendCard_Write).

const ROLLS := [0x2d2, 0x2d4, 0x2d0]  # lines move for one more below, above; stand again (FriendBook_BuildList)

const COVER := [0x2be, 0x2c0, 0x2c2]  # picture and count beside the list: built, comes, goes
const PAPER := [0x2ca, 0x2cc, 0x2ce]  # the list
const CARD := [0x2c4, 0x2c6, 0x2c8]   # the page of one friend
const ORDER := [[0x204, 0x208, 6, "L1"], [0x206, 0x20a, 7, "R1"]]      # L1 and R1: built, swings, part of the list it stands at, its press for the mouse (PageCursor_Build, FriendBook_Step)
const OTHERS := [[0x2aa, 0x2ac, 8, "up"], [0x2ae, 0x2b0, 9, "down"]]     # up and down, at parts of the card (FriendCard_Step)
const APPEARS := 8.0               # rounds until a large picture is quite there (FriendPortrait_Step, FriendCard_Step)

var _list: Thing                   # names; null while one friend is open
var _count: Thing                  # how many, and the large picture; goes and comes with the list
var _card: Thing                   # page of one friend, null = shut
var _signs: Array[Thing] = []      # the two at the list or at the card; empty while that still moves in
var _large_now := 0                # number of the large picture
var _large_part: Piece             # where it is; null = none
var _there := 0.0                  # rounds since it came
var _over := false                 # the book is shut: nothing is written any more
var _cover_for := ""               # the cover names the button of this hand (PortControls.in_hand); "" = as the game has it


## The page as what it is.
func _p() -> PortFriendsPage:
	return page as PortFriendsPage


## Ground, count and list.
func _build() -> void:
	black_behind()
	put(0x2bc, -1)
	_open_list()


## Picture, count and list come in, also when the page of a friend is shut again (FriendBook_StepPage).
func _open_list() -> void:
	_count = put(COVER[0], COVER[1])
	_list = put(PAPER[0], PAPER[1])


## Both go, and their two signs with them.
func _shut_list() -> void:
	_drop_signs()
	away(_list, PAPER[2])
	away(_count, COVER[2])
	_count.part(1).show(false)
	_list = null
	_count = null


## The book is shut: list and count slide out while it grows dark (FriendBook_StepPage).
func slide_out() -> void:
	if _list:
		_shut_list()
	_over = true
	touched = true


## The signs stand at once and go at once (PageCursor_Leave).
func _drop_signs() -> void:
	for t in _signs:
		_along.erase(t)
		signs.erase(t)
		leave(t)
	_signs.clear()


## The signs come when the list or the card has come in; with a single friend there is nobody to go to. A new large picture grows from clear to full.
func step() -> void:
	super()
	if _over:
		return
	_name_button()
	var at := _card if _card else _list
	if not _signs and not at.runs.has(0) and (at == _list or _p().friends > 1):
		for of: Array in OTHERS if at == _card else ORDER:
			var t := put(of[0], of[1])
			follow(t, at, of[2])
			signs[t] = [2, of[3]]
			_signs.append(t)
		_go_along()
	if _large_part and _there < APPEARS:
		_there = APPEARS if still else _there + 1
		_large_part.colour(Color(_large_part.colours[0], _there / APPEARS))
		queue_redraw()


## Ten names; who is no friend yet has question marks. A mark shows those who are new. Or the page of one friend.
func _paint() -> void:
	var p := _p()
	no_knob = p.opened or _over
	if _over:
		return
	if p.opened:
		if not _card:
			_shut_list()
			_card = put(CARD[0], CARD[1])
		_write_card(p)
		return
	if _card:
		_drop_signs()
		_card.part(0xd).show(false)
		away(_card, CARD[2])
		_card = null
		_open_list()
	say(_list.part(4), caption(47, "Friends"))
	say(_list.part(5), caption(52 if p._by_group else 51), 0, 1)
	_large(_count.part(1), 1004 if p.friends == p.people else 1003)
	say(_count.part(3), caption(46, "Total"))
	pair(_count, 2, p.friends, p.people, 3)
	lines(_list, 8, 0x1e, p.list, ROLLS)
	var now := rolled(_list, p.list, ROLLS)
	for i in 11:
		var k := now[i]
		if k >= 0 and not p.list.texts[k][2]:            # as many question marks as the name has letters
			say(_list.part(8 + i), "?".repeat(PortMenu.name_of(data, p._all[k]).length()))
		_list.part(0x13 + i).show(k >= 0 and p.is_new(p._all[k]))
	scroll(_list, 1, 8, 0x11, p.list.at, p._all.size())


## Captions, name, race, gender, a few words, his number among all, and whether he is new (FriendCard_Write).
func _write_card(p: PortFriendsPage) -> void:
	spots.clear()
	var who: int = p._all[p.list.at]
	var told: Array = PortBag.more(data).whom.get(str(who), ["", "", ""])
	for i in 3:
		say(_card.part(1 + i), caption(48 + i))
		say(_card.part(4 + i), PortMenu.name_of(data, who) if i == 0 else str(told[i - 1]))
	say(_card.part(7), str(told[2]), 0, 0, LINE)
	pair(_card, 0xb, p.number(), p.people, 3)            # his number (FriendBook_ShownNumber)
	_card.part(0xa).show(p.is_new(who))
	_large(_card.part(0xd), who)
	_card.part(0xc).show(false)


## The cover says how to shut the book, by the button in the player's hand.
func _name_button() -> void:
	var hand := PortControls.in_hand()
	if hand != _cover_for and _large_part and _large_now in PortButtonSigns.COVERS:
		_cover_for = hand
		_large_part.picture = PortButtonSigns.cover(_open(data.path_join("flat/friend_%d.png" % _large_now)), hand)
		queue_redraw()


## Has the page of one friend come in, and is his large picture quite there?
func card_there() -> bool:
	return _card != null and not _card.runs.has(0) and (_large_part == null or _large_part.picture == null or _there >= APPEARS)


## The large picture of a person, or the cover of the book (FriendCard_Step, FriendPortrait_Step).
func _large(p: Piece, n: int) -> void:
	if p != _large_part or n != _large_now:
		_large_part = p
		_large_now = n
		_there = 0.0
		p.picture = _open(data.path_join("flat/friend_%d.png" % n))
		_cover_for = ""
	_name_button()
	p.show(p.picture != null)
	p.colour(Color(p.colours[0], 1.0 if still else _there / APPEARS))


## The list looks at no button while it moves (FriendBook_Pressed).
func _waits_with(_what: String) -> bool:
	return true
