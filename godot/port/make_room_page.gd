class_name PortMakeRoomPage
extends PortPage
## The party is full and somebody joins: who leaves? (window 20: PartyNote_MakePage, PartyPlaces_Pressed, PartyNote_WatchChoice). It cannot be left without an answer. The answer: the person.

const PLACES := 4                  # there are five in the party, but the page has only four
const NOW := [31, "Current Party"]      # lines of the windows' own words
const WHO := [44, "Remove who from party?"]  # caption
const SURE := [28, "Remove this\ncharacter?"]  # question
const YES := [29, "Yes"]  # its answers
const NO := [30, "No"]  # the other one

var field: PortField
var party: Array = []              # [who, must stay]
var comes := 0                     # who joins


## The page for `who`, who wants to join, with the first four of the party.
static func open(of: PortField, who: int) -> PortMakeRoomPage:
	var p := PortMakeRoomPage.new()
	p.field = of
	p.comes = who
	p.party = of.state.first_four()
	return p


## Neither the leader nor somebody the story keeps. one: [person, must stay].
static func can_leave(state: PortState, one: Array) -> bool:
	if one.is_empty() or one[0] == state.leads:
		return false
	for slot: Array in state.first_four():
		if slot[0] == one[0]:
			return not slot[1]
	return one[0] == 0 and state.first_four().size() < PLACES


## One of the words above: line[0] of the windows' texts, line[1] if the data has none.
func told(line: Array) -> String:
	return PortShopPage.told(field.data, line[0], line[1])


## Fills the four lines (PartyNote_MakePage). The hand begins at the first, the leader, who cannot go (PartyPlaces_SetActive 0039e7f0).
func _ready() -> void:
	list = Rows.new(PLACES, 360, 22)
	ground(box(column([words(told(WHO), 24, GOLD), list])))
	list.fill(party.map(func(p: Array) -> Array: return [PortMenu.name_of(field.data, p[0]), "", can_leave(field.state, p)]), 0)
	noise(PAGE_COMES)


## Circle only makes the noise of a refusal, and the hand stops at both ends. PartyPlaces_Pressed.
func act(what: String) -> void:
	if what == "no" and not above:
		noise(REFUSE)
		return
	if not above and (what in ["page up", "page down"] or what == "up" and list.at == 0 or what == "down" and list.at == party.size() - 1):      # no ring
		return
	super(what)


## Asks "Remove this character?" with the hand at Yes; the page closes with that person. PartyNote_WatchChoice.
func _chosen(n: int) -> void:
	var question := PortQuestion.ask(told(SURE), [told(YES), told(NO)], 0, "party", true)
	question.silent = 0                                  # the plate that says who leaves has a noise of its own (PartyAsk_Pressed 0039d710)
	over(question, func(sure: int) -> void:
		if sure == 0:
			close(party[n][0]))


## The page as the game draws it (look_make_room.gd).
func _picture() -> PortLook:
	return PortLookMakeRoom.new()
