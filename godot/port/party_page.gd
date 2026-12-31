class_name PortPartyPage
extends PortPage
## The page "List of Friends" (window 13, PartyList_Step): the four places of the party at the left, the friends in the middle, the one under the cursor at the right.
## A place is chosen first, then who takes it. L1 and R1 change the order of the list. The answer: 1 = the party has changed, 2 = it is as before.
## All rules are in party_choice.gd. The words are the game's own (lines of PortBag.more().shop).

const CAPTION := [27, "List of Friends"]
const NOW := [31, "Current Party"]
const REMOVE := [56, "Remove"]     # first line of the friends: nobody comes
const END := [57, "End"]           # last line of the places
const SURE := [55, "Continue with\nthis party?"]
const YES := [29, "Yes"]
const NO := [30, "No"]
const BY := 47                     # line of the first order, the other seven follow
const FREE := "----"               # a place without anybody

var field: PortField
var choice: PortPartyChoice
var asked := false                 # the friends have the cursor, not the places
var _places := Rows.new(PortPartyChoice.PLACES + 1, 230, 20)
var _friends := Rows.new(10, 300, 20)
var _place := 0                    # whose place is to be taken
var _last := 0                     # number of the place chosen last, or where the hand began
var _order: Label                  # by what the list is ordered
var _card: Label                   # values of the one under the cursor


## For this game.
static func open(of: PortField) -> PortPartyPage:
	var p := PortPartyPage.new()
	p.field = of
	p.choice = PortPartyChoice.of(of.state, of.data)
	return p


## One of the words above.
func told(line: Array) -> String:
	return PortShopPage.told(field.data, line[0], line[1])


## Places, friends and card side by side. PartyList_MakePage.
func _ready() -> void:
	_order = words("", 18, GREY)
	_card = words("", 20)
	_card.custom_minimum_size = Vector2(250, 330)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(column([words(told(NOW), 20, GOLD), _places])))
	both.add_child(box(column([_order, _friends])))
	both.add_child(box(_card))
	ground(column([words(told(CAPTION), 28, GOLD), both], 12))
	_fill_friends()
	_to_places()
	noise(PAGE_COMES)


## The four places and the end; pale who cannot leave. The cursor goes to the first free place, or to the end when all are taken; after a "no" to the question (again)
## it goes to the place chosen last. PartyPlaces_Write, PartyPlaces_SetActive, PartyPlaces_WatchQuestion.
func _to_places(again := false) -> void:
	asked = false
	list = _places
	_places.lit = true
	_friends.lit = false
	_friends.draw_up()
	var rows := range(PortPartyChoice.PLACES).map(func(n: int) -> Array:
		var who := choice.at(n)
		return [PortMenu.name_of(field.data, who) if who else FREE, "", choice.can_leave(who)])
	if not again:
		_last = choice.draft.size() if choice.draft.size() < PortPartyChoice.PLACES else 0
	_places.fill(rows + [[told(END), "", true]], _last if again else choice.draft.size())
	_moved()


## Nobody and all friends in their order; pale who comes along already. FriendList_Write.
func _fill_friends() -> void:
	_friends.fill(choice.lines.map(func(who: int) -> Array:
		return [PortMenu.name_of(field.data, who) if who else told(REMOVE), "", not choice.is_in(who)]))
	_order.text = "%s   %s: other order" % [PortShopPage.told(field.data, BY + choice.order, ""), PortControls.called("LR", PortPad.by_pad)]


## The ends of the places do not lead round to each other (PartyPlaces_FillEntries), as on the page where one makes room. Those of the friends do, also when they scroll.
func act(what: String) -> void:
	if not above and not asked and (what == "up" and list.at == 0 or what == "down" and list.at == list.texts.size() - 1):
		return
	if not above and not asked and what in ["page up", "page down"]:      # only a list that rolls has pages (Menu_Update 0031eca0)
		return
	if what == "yes" and not above and not asked and list.at < PortPartyChoice.PLACES:
		_last = list.at                                  # also if he cannot leave
	super(what)


## Number of the place that is to be given to somebody else, for the picture.
func taken() -> int:
	return _last


## A place: now the friends have the cursor. A friend: he takes it. The end: a question. PartyPlaces_Pressed, FriendList_Pressed, PartyList_Step.
func _chosen(n: int) -> void:
	if asked:
		choice.replace(choice.lines[n], _place)
		_fill_friends()
		_to_places()
	elif n == PortPartyChoice.PLACES:
		_ask()
	else:
		_place = choice.at(n)
		_last = n
		asked = true
		list = _friends
		_places.lit = false
		_places.draw_up()
		_friends.lit = true
		_fill_friends()
		_moved()


## Circle: from the friends back to the places without a change, from the places to the question.
func _left() -> void:
	if asked:
		_to_places()
	else:
		_ask()


## "Continue with this party?" Yes makes it real; otherwise one goes on choosing.
func _ask() -> void:
	over(PortQuestion.ask(told(SURE), [told(YES), told(NO)], 0, "party", true), func(sure: int) -> void:
		if sure != 0:
			_to_places(true)
			return
		var other := choice.changed()
		if other:
			choice.apply(field.people.days)
		close(1 if other else 2))


## The next order or the one before, in a circle; the cursor stays on its line. PartyOrder_Step.
func _turned(by: int) -> bool:
	choice.sort(posmod(choice.order + by, PortPartyChoice.ORDERS))
	_fill_friends()
	noise(PAGE_COMES)
	_moved()
	return true


## L1 and R1 change the order also while the hand is on its way or a list rolls: the page itself looks at them in every picture, not the lists (PartyList_Step 003a1f10). Not while the question is open.
func _deaf_to(what: String) -> bool:
	return not what in ["L1", "R1"] and super(what)


## Who is under the cursor: a person, or 0.
func who() -> int:
	return choice.lines[list.at] if asked else choice.at(list.at)


## Name, level and values. PartyList_ShowPerson, PartyCard_Write.
func _moved() -> void:
	var v := PortMenu.values_of(field.state, field.data, who()) if who() else null
	if not v or not v.record:
		_card.text = ""
		return
	_card.text = "%s\n%s %d\n\nHP  %d / %d\n" % [PortMenu.name_of(field.data, who()), "LV", int(v.record["level"]), int(v.record["hp"]), v.most_hp()]
	var four := [v.attack, PortShopPage.worn_defence(v), v.with_bonus("eva"), v.with_bonus("luk")]
	for i in 4:
		_card.text += "\n%s  %d" % [said(field.data, "captions", i, ["STR", "DEF", "EVA", "LCK"][i]), four[i]]


## The page as the game draws it (look_party.gd).
func _picture() -> PortLook:
	return PortLookParty.new()
