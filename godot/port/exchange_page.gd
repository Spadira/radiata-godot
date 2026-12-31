class_name PortExchangePage
extends PortPage
## After a fight, when something found had no room: won things and own ones change places, and what is left of the won ones at the end is lost (ResultPage_StepDiscard, WonDiscard, BagDiscard).
## At the left the things won with "End" below them, at the right the leader's bag. A won thing is chosen first, then the own one that goes for it.

const TITLES := {won = 8, own = 7, help = 9, end = 11}  # lines of the result page's words
const ASKS := [24, 25, 26]         # "End?", yes, no

var field: PortField
var under: PortResultPage          # the page of the result, whose boxes slide out below; null without its pictures
var won: Array = []                # things without room: [thing, how many]
var own: Array = []                # the leader's: [thing, how many, worn]
var things := WonRows.new(5, 420, 20)  # the lines with the won ones and "End"
var bag := Rows.new(8, 420, 20)        # and with the own ones; `list` is one of the two
var _words: Array = []             # of the result page
var _about: Label                  # explanation, on the plain page


## The lines of the won things. The last of `texts` is "End", which stands below the list and does not scroll with it. The hand gets there from both ends, held down only
## when everything fits on one page; from "End" on it takes a new press (WonDiscard_LineUp, _LineDown, _PageUp, _PageDown, _ReadPad).
class WonRows:
	extends Rows
	var held := false              # the press that counts just now is one that is held

	## Number of the line "End": as many things there are.
	func end() -> int:
		return maxi(texts.size() - 1, 0)

	## Up or down. From "End" down leads to the first thing and up to the last.
	func move(by: int, round_about := true) -> void:
		var to := at + by
		var fresh := round_about and not held
		var fits := end() <= shown
		if at == end():
			to = (0 if by > 0 else end() - 1) if fresh or by < 0 and fits else at
		elif to < 0:
			to = end() if fresh else at
		elif to == end():
			to = end() if fresh or fits else at
		at = maxi(to, 0)
		draw_up()

	## A page on or back; from the last page to the last thing, then to "End", then to the first page.
	func turn(by: int, fresh := true) -> void:
		var furthest := maxi(end() - shown, 0)           # line at the top of the last full page
		var to := clampi(first + by * shown, 0, furthest)
		var border := end() - 1 if by > 0 else 0
		if at == end():
			if fresh:
				move(by)
			return
		if to != first:
			at += to - first
			first = to
		elif at != border:
			at = border
		elif fresh:
			at = end()
		draw_up()

	## Scrolls so that the thing at the hand is seen; "End" leaves the lines as they are.
	func draw_up() -> void:
		version += 1
		if at < end():
			first = clampi(first, maxi(at - shown + 1, 0), at)
		first = mini(first, maxi(end() - shown, 0))
		write_soon()

	## The words; none for "End".
	func _write() -> void:
		for i in shown:
			var n := first + i
			var there := n < end()
			for k in 2:
				(_lines[i].get_child(0).get_child(k) as Label).text = str(texts[n][k]) if there else ""


## left_over: [thing, how many] for each, result: the page below.
static func open(of: PortField, left_over: Array, result: PortResultPage) -> PortExchangePage:
	var p := PortExchangePage.new()
	p.field = of
	p.won = left_over.duplicate(true)
	p.under = result
	return p


## Would this thing fit if something else were thrown away? Piles only when he has none of it, single things below 99 (ResultPage_StepItems).
static func helps(state: PortState, data: String, n: int) -> bool:
	var has: int = state.things.get(state.leads, {}).get(n, 0)
	return has < PortBag.PILE if PortBag.single(data, n) else has == 0


## Line n of the result page's words.
func word(n: int) -> String:
	return str(_words[n]) if n < _words.size() else ""


## Both lists beside each other, the explanation below. The hand begins at the first won thing.
func _ready() -> void:
	_words = PortRecords.more(field.data).get("words", [])
	list = things
	bag.lit = false
	_about = words("", 18)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(column([words(word(TITLES.won), 22, GOLD), things])))
	both.add_child(box(column([words(word(TITLES.own), 22, GOLD), bag])))
	ground(column([words(word(TITLES.help), 24, GOLD), both, _about], 12), 0.2)
	_fill()


## Both lists anew. Pale and not to be chosen: won things of which 99 fit on one place, whatever the reason why they had no room; own ones that are worn or must not be thrown away.
## The things of the story are not among the own ones (WonDiscard_Fill, BagDiscard_Fill).
func _fill() -> void:
	var rows := won.map(func(e: Array) -> Array: return [PortBag.thing(field.data, e[0]).get("name", ""), str(e[1]), e.size() > 2 or PortBag.single(field.data, e[0]) and helps(field.state, field.data, e[0])])
	things.fill(rows + [[word(TITLES.end), "", true]])
	own = PortBag.entries(field.state, field.data, field.state.leads).filter(func(e: Array) -> bool: return not PortBag.important(field.data, e[0]))
	bag.fill(own.map(func(e: Array) -> Array: return [PortBag.thing(field.data, e[0]).get("name", ""), str(e[1]), not e[2] and int(PortBag.thing(field.data, e[0]).bits) & 0x80 != 0]))
	_moved()


## The thing at the hand, 0 = none.
func at_hand() -> int:
	var of: Array = won if list == things else own
	return of[list.at][0] if list.at < of.size() else 0


## The explanation follows the hand; "End" has none.
func _moved() -> void:
	_about.text = said(field.data, "things", at_hand()) if at_hand() else ""


## Do L2 and R2 turn this list? Here only one with more lines than fit (DiscardList_ReadPad knows neither, the menu itself only turns what rolls).
func _has_pages() -> bool:
	return (things.end() if list == things else own.size()) > list.shown


## While the lines still move, up and down do not count.
func act(what: String) -> void:
	list.has_pages = _has_pages()
	if not above and what in ["up", "down", "page up", "page down"] and picture and picture.has_method("rolling") and picture.call("rolling"):
		return
	things.held = again
	super(what)


## A won thing: now the bag. An own one: they change places, and the hand goes back. "End": is that all?
func _chosen(n: int) -> void:
	if list == bag:
		_exchange(things.at, n)
		_go_to(things)
	elif n == things.end():
		_ask()
	else:
		_go_to(bag)


## Out of the bag back to the won things. There the hand goes to "End" first, and from there on it asks (DiscardList_ReadPad).
func _left() -> void:
	if list == bag:
		_go_to(things)
	elif things.at == things.end():
		_ask()
	else:
		things.at = things.end()
		things.draw_up()


## "End?" Yes ends it, what is still among the won things is lost. That yes is heard only once, when the page before goes (DiscardQuestion_ReadPad, ResultPage_StepEnd).
func _ask() -> void:
	var question := PortQuestion.ask(word(ASKS[0]), [word(ASKS[1]), word(ASKS[2])], 0, "result", true)
	question.silent = 0
	over(question, func(answer: int) -> void:
		if answer == 0:
			close(null))


## This list has the hand now.
func _go_to(which: Rows) -> void:
	list = which
	things.lit = list == things
	bag.lit = list == bag
	_moved()
	if picture:
		picture.touched = true


## Won thing k and own one n change places. Refused is it when the won one is a pile and he has some of it already, or belongs to the story and its ten places are taken (Items_Replace); as in the original nobody asks for that:
## the won thing is gone, and his own one stands in both lists (docs/original-bugs.md of radiata-decomp).
func _exchange(k: int, n: int) -> void:
	var new: Array = won[k]
	var old: Array = own[n]
	won[k] = [old[0], old[1], true]                      # the third: it was his own, so it can be chosen, whatever it is
	var state := field.state
	var who := state.leads
	if PortBag.important(field.data, new[0]) or not PortBag.single(field.data, new[0]) and state.things[who].has(new[0]):
		_fill()
		return
	if PortBag.single(field.data, old[0]):
		PortBag.take_piece(state, who, old[0], false, old[3])      # the piece that lies here; add() would try the worn one of two equal ones first and take none
	else:
		PortBag.add(state, field.data, who, old[0], -old[1])
	PortBag.add(state, field.data, who, new[0], new[1])
	PortBag.put_at(state, who, new[0], old[3])
	_into_place(state.things[who], new[0], own.slice(0, n).map(func(e: Array) -> int: return e[0]))
	_fill()


## The new thing stands where the old one was (BagDiscard_PutWon, Items_Replace) and not at the end: right behind the last of the things that stood `before` it.
static func _into_place(bag: Dictionary, new: int, before: Array) -> void:
	if not bag.has(new):                                 # it found no room: the bag is not touched
		return
	var order := bag.keys()
	order.erase(new)
	var to := 0
	for n: int in before:
		to = maxi(to, order.find(n) + 1)
	order.insert(to, new)
	var many := bag.duplicate()
	bag.clear()
	for n: int in order:
		bag[n] = many[n]


## The page as the game draws it (look_exchange.gd).
func _picture() -> PortLook:
	return PortLookExchange.new()
