class_name PortBoxPage
extends PortPage
## Shelf of books, library, phonograph, and handing something over (window 7, kinds 0 to 7; BoxPage_Step, Phonograph_Do).

const HEADS := [9, 10, 7, 8, 11, 12, 13, 6]                # texts of the boxes, for each kind
const PLAY := 6  # kinds: the phonograph
const GIVE := 7  # something is handed over to somebody

var field: PortField
var how := 0  # which kind, 0 to 7
var from := 0  # whose things are shown
var to := 0  # who gets them
var only := 0  # a kind of thing, 0 = all
var _shown: Array = []  # [thing, how many, worn, place] for each line
var _about: Label  # explanation of the thing


## kind: 0 to 7 as in the window's order, giver: whose things, taker: who gets one, just: only things of this kind.
static func open(of: PortField, kind: int, giver: int, taker: int, just := 0) -> PortBoxPage:
	var p := PortBoxPage.new()
	p.field = of
	p.how = kind
	p.from = giver
	p.to = taker
	p.only = just
	return p


## List at the left, explanation at the right, the heading of this kind above.
func _ready() -> void:
	list = Rows.new(8, 520, 20)
	_about = words("", 20)
	_about.custom_minimum_size = Vector2(360, 200)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(_about))
	ground(column([words(headline(), 28, GOLD), both], 12))
	_fill()


## What the page asks, above its list (BoxList_Write).
func headline() -> String:
	return PortShopPage.told(field.data, HEADS[how] if how < HEADS.size() else 6, "Which one?")


## Reads the box anew. A line is pale when the taker has no room for the thing.
func _fill() -> void:
	_shown = PortGoods.box(field.state, field.data, how, from, only)
	if how == PLAY:
		_shown.push_front([0, 0, false, -1])                 # the first line stops the music
	list.fill(_shown.map(func(e: Array) -> Array:
		if e[0] == 0:
			return [PortShopPage.told(field.data, 25, "Stop"), "", true]
		return [PortBag.thing(field.data, e[0]).name, str(e[1]), how in [PLAY, GIVE] or PortBag.has_room(field.state, field.data, to, e[0])]))
	_moved()


## The explanation follows the cursor.
func _moved() -> void:
	var n: int = _shown[list.at][0] if _shown else 0
	_about.text = PortBag.more(field.data).said.get(str(n), said(field.data, "things", n)) if n else PortShopPage.told(field.data, 26) if how == PLAY else ""


## A pale line says why, instead of only making the noise for no.
func act(what: String) -> void:
	if what == "yes" and not above and _shown and not list.texts[list.at][2]:
		noise(REFUSE)
		over(PortNote.open(PortShopPage.told(field.data, 42, "Inventory is full")))
		return
	super(what)


## The thing of this line big; "Stop" has no sheet (BoxList_Pressed).
func _square() -> bool:
	var n: int = _shown[list.at][0] if _shown else 0
	if n == 0:
		return false
	over(PortBigPage.open(PortBag.thing(field.data, n).name, _about.text, PortMore.picture_of(field.data, n), 0, "screens").from("box"))
	return true


## Asks first; then it plays the record, or moves one piece. Handed over (GIVE) it only leaves the giver, the script gets its number, and the page closes with 1.
func _chosen(n: int) -> void:
	var item: int = _shown[n][0]
	var place: int = _shown[n][3]
	over(PortQuestion.ask(PortShopPage.told(field.data, 0, "You sure?"), [PortShopPage.told(field.data, 1, "Yes"), PortShopPage.told(field.data, 2, "No")], 0, "move", true), func(answer: int) -> void:
		if answer != 0:
			return
		if how == PLAY:                                  # a record: its music in the room, 0 = quiet
			field.people.play_record(PortGoods.word(field.data, item) if item else 0)
			return
		if how == GIVE:                                  # the other one does not get it; the script only learns what it was
			PortBag.take_piece(field.state, from, item, false, place)
			field.people.handed = item
			close(1)
		else:
			if how == 4 and field.state.things[from][item] == 1 and field.state.vars[26] == PortGoods.word(field.data, item):
				field.people.play_record(0)              # the last one of the record that plays
			PortGoods.move_one(field.state, field.data, from, to, item, place)
			_fill())


## Going back closes with 1; when something should be handed over it asks first and closes with 2, which tells the script that nothing was given.
func _left() -> void:
	if how != GIVE:
		close(1)
		return
	over(PortQuestion.ask(PortShopPage.told(field.data, 14, "Cancel?"), [PortShopPage.told(field.data, 16, "No"), PortShopPage.told(field.data, 15, "Yes")], 0, "give", true), func(answer: int) -> void:
		if answer != 0:                                  # here No stands above Yes, and circle leaves (BoxAsk_FillEntries)
			close(2))


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookBox.new()
