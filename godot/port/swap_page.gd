class_name PortSwapPage
extends PortExchangePage
## What was found with a full bag (window 24): new things at the left with "End" below them, own ones at the right; they change places, and what is still at the left at the end is left behind
## (GotSwap_Step, GotSwap_PressedNew, GotSwap_PressedOwn). The same way of choosing as after a fight; other words, other rules.

const WORDS := {8: 0x43, 7: 0x42, 9: 0x44, 11: 0x39, 24: 0x46, 25: 0x1d, 26: 0x1e}      # line of the result page -> line of the windows' texts
const MUST := 0x45                 # their line for things that may not be left behind
const MAY_GO := 0x80               # bit in the bits of a thing: it may be thrown away


## left_over: [thing, how many] for each.
static func with(of: PortField, left_over: Array) -> PortSwapPage:
	var p := PortSwapPage.new()
	p.field = of
	p.won = left_over.duplicate(true)
	return p


## It opens with a noise (GotSwap_Step).
func _ready() -> void:
	super()
	noise(PAGE_COMES)


## The words of this window instead of those after a fight.
func word(n: int) -> String:
	return PortShopPage.told(field.data, WORDS[n], "")


## May this thing be left behind or given up?
func may_go(n: int) -> bool:
	return int(PortBag.thing(field.data, n).bits) & MAY_GO != 0


## May he leave? Only when nothing lies there that he must take (GotSwap_MayLeave).
func may_leave() -> bool:
	return won.all(func(e: Array) -> bool: return may_go(e[0]))


## Every new thing can be chosen, whatever it is; the rest is as after a fight (GotSwap_WriteNew, GotSwap_WriteOwnLine).
func _fill() -> void:
	super()
	for i in won.size():
		things.texts[i][2] = true


## The thing at the hand big, silent when closed over his own (GotSwap_PressedOwn); at "End" only the sound for no.
func _square() -> bool:
	var n := at_hand()
	if n:
		over(PortBigPage.open(PortBag.thing(field.data, n).name, _about.text, PortMore.picture_of(field.data, n), 0, "screens").from("swap" if list == things else "box"))
	elif list == things:
		noise(REFUSE)
	return true


## The new things have no pages, the own ones always (GotSwap_PressedNew, GotSwap_PressedOwn).
func _has_pages() -> bool:
	return list == bag


## At "End": the notice when a thing must be taken, else the question.
func act(what: String) -> void:
	if not above and list == things and things.at == things.end() and what in ["yes", "no"] and not may_leave():
		noise(REFUSE)
		var note := PortNote.open(word_must())
		note.style = "swap"
		over(note)
		return
	super(what)


## "Obtain the item in red".
func word_must() -> String:
	return PortShopPage.told(field.data, MUST, "")


## "End?"
func _ask() -> void:
	over(PortQuestion.ask(word(ASKS[0]), [word(ASKS[1]), word(ASKS[2])], 0, "swap", true), func(answer: int) -> void:
		if answer == 0:
			close(null))


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookSwap.new()
