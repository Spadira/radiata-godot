class_name PortLookParty
extends PortLook
## Who comes along, as the game draws it (window 13, PartyList_MakePage): the four places at the lower left, the card of the one at the hand above them,
## the friends at the right with the bar that says how they are ordered, and between both a sign that points to the side that has the buttons.

const PLACES := [0xe4, 0xe6]       # built, comes
const PLACES_LIT := [0xf8, 0xf6]   # paper of the places: resting, with the buttons (PartyPlaces_Light)
const FRIENDS := [0xd2, 0xd4]      # built, comes
const ROLLS := [0xda, 0xdc, 0xd8]  # lines move for one more below, above; stand again (FriendList_Build)
const FRIENDS_LIT := [0xfc, 0xfa]  # paper of the friends: resting, with the buttons (FriendList_Light)
const CARD := [0xfe, 0x100]        # built, comes
const SIDE := [0xea, 0xec, 0xf4]   # built, comes, swings to and fro without end
const SIDE_TURNS := [0xf2, 0xf0]   # sign turned to the places, to the friends (PartySide_Toggle)
const ORDER := [0x184, 0x186]      # the bar: built, comes
const ARROWS := [[0x18a, 0x18e, "L1"], [0x18c, 0x190, "R1"]]      # at its two ends: built, swings, the press it stands for (PartyList_ArrowAnimations)
const NOW := 4                     # parts of the places: headline
const NAMES := 5                   # the four names
const FRAMES := 9                  # and the frames behind them
const END := 0xd                   # the word at the end
const END_FRAME := 0xe             # and what the hand points at there
const ROWS := 3                   # parts of the friends: ten names
const UNDER := 0xe                 # what the hand points at for each
const PAPER := 2                   # what the knob stands beside
const HEAD := 0x1a                 # their headline

var _places: Thing                 # moving pictures
var _friends: Thing                # the list
var _card: Thing                   # of the one at the hand
var _side: Thing                   # the sign between
var _order: Thing                  # the bar
var _chosen: Thing                 # the bright line stays at the place chosen while the friends have the hand
var _arrows: Array[Thing] = []     # at its ends; empty while the bar still slides or the question is open
var _must: Array[Color] = []       # frame of one who has to stay, a colour for each corner
var _may: Array[Color] = []        # frame of the others and of a free place
var _asked := false                # the friends were lit when it was drawn last


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## The page as what it is.
func _p() -> PortPartyPage:
	return page as PortPartyPage


## Puts up all five; the places have the buttons at first. PartyList_MakePage.
func _build() -> void:
	_card = put(CARD[0], CARD[1])
	_friends = put(FRIENDS[0], FRIENDS[1])
	_places = put(PLACES[0], PLACES[1])
	_must = _places.part(FRAMES).colours.duplicate()
	_may = _places.part(FRAMES + 1).colours.duplicate()
	then(_places, PLACES_LIT[1])
	_side = put(SIDE[0], SIDE[1])
	then(_side, SIDE[2])
	_order = put(ORDER[0], ORDER[1])
	_chosen = put(BAR, -1)


## The arrows of the bar come when it has slid in, and are away while the question is open. PartyOrder_Step, PartyList_Step.
func step() -> void:
	super()
	var there := not _p().above and _order.runs.is_empty()
	if there == not _arrows.is_empty():
		return
	for i in 2:
		if there:
			var a := put(ARROWS[i][0], ARROWS[i][1])
			follow(a, _order, 2 + i)
			signs[a] = [2, ARROWS[i][2]]
			_arrows.append(a)
		else:
			_along.erase(_arrows[i])
			signs.erase(_arrows[i])
			leave(_arrows[i])
	if not there:
		_arrows.clear()
	_go_along()


## Writes everything the page says. PartyPlaces_Write, FriendList_Write, PartyOrder_Write.
func _paint() -> void:
	var p := _p()
	if p.asked != _asked:
		_asked = p.asked
		then(_places, PLACES_LIT[int(not _asked)])
		then(_friends, FRIENDS_LIT[int(_asked)])
		_side.begin(SIDE_TURNS[int(_asked)])
	say(_places.part(NOW), p.told(PortPartyPage.NOW))
	for i in PortPartyChoice.PLACES:
		var who := p.choice.at(i)
		var stays := who != 0 and not p.choice.can_leave(who)
		say(_places.part(NAMES + i), PortMenu.name_of(data, who) if who else "", DARK if stays else 0)
		_places.part(FRAMES + i).colours = (_must if stays else _may).duplicate()
	say(_places.part(END), p.told(PortPartyPage.END))
	say(_friends.part(HEAD), p.told(PortPartyPage.CAPTION))
	lines(_friends, ROWS, UNDER, p._friends, ROLLS)
	if not p.asked:
		for i in PortPartyChoice.PLACES:
			spots[i] = [_places, FRAMES + i]
		spots[PortPartyChoice.PLACES] = [_places, END_FRAME]
	scroll(_friends, PAPER, UNDER, UNDER + 9, p._friends.at, p._friends.texts.size(), p.asked)
	say(_order.part(1), PortShopPage.told(data, PortPartyPage.BY + p.choice.order, ""), 0, 1)
	_chosen.pieces_shown = p.asked
	if p.asked:
		lay_bar(_chosen, [_places, FRAMES + p.taken()])
	PortPartyCard.write(self, _card, p.field.state, p.who())
