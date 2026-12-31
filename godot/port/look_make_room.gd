class_name PortLookMakeRoom
extends PortLook
## The four of the party, the card of the one at the hand, and the card of the one who comes (PartyPlaces_Write, PartyCard_Write, PartySide_Build, PartyPlate_Write).

const PLACES := [0xe4, 0xe6, 0xf6] # moving pictures of the list: built, comes, glows
const CARD := [0xfe, 0x100]        # card of the one at the hand: built, comes
const NEW := [0x17e, 0x180]        # card of the one who comes
const SIDE := [0x192, 0x194]       # the bar at the side
const PLATE := [0x172, 0x174]      # the paper with the question
const NAMES := 5                   # and the frames of them from here on
const FRAMES := 9                  # first of the four frames
const STAYS := 0x80282828          # colour of a name that cannot be chosen

var _places: Thing  # moving picture
var _card: Thing  # card at the hand
var _new: Thing  # card of the newcomer


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## Puts up list, both cards, the bar at the side and the question. Who has to stay is written in grey, and his frame is another. PartyPlaces_Write.
func _build() -> void:
	var p := page as PortMakeRoomPage
	_places = put(PLACES[0], PLACES[1])
	then(_places, PLACES[2])
	var must: Array[Color] = _places.part(FRAMES).colours.duplicate()
	var may: Array[Color] = _places.part(FRAMES + 1).colours.duplicate()
	say(_places.part(4), p.told(PortMakeRoomPage.NOW))
	for i in PortMakeRoomPage.PLACES:
		var there := i < p.party.size()
		var stays := there and not PortMakeRoomPage.can_leave(p.field.state, p.party[i])
		say(_places.part(NAMES + i), PortMenu.name_of(data, p.party[i][0]) if there else "", STAYS if stays else 0)
		_places.part(FRAMES + i).colours = (must if stays else may).duplicate()
	put(SIDE[0], SIDE[1])
	_card = put(CARD[0], CARD[1])
	_new = put(NEW[0], NEW[1])
	PortPartyCard.write(self, _new, p.field.state, p.comes)
	var plate := put(PLATE[0], PLATE[1])
	PortPlate.say_on(plate, [p.told(PortMakeRoomPage.WHO)])


## The hand has moved: where it points, and the card of that person.
func _paint() -> void:
	var p := page as PortMakeRoomPage
	for i in p.party.size():
		spots[i] = [_places, FRAMES + i]
	PortPartyCard.write(self, _card, p.field.state, p.party[p.list.at][0])
