class_name PortLookSwap
extends PortLook
## The page for things found with a full bag: headline, new things, own things, explanation (GotSwap_MakePage, GotSwap_BuildNew, GotSwap_WriteNew, GotSwap_BuildOwn, GotSwap_WriteOwnLine).

const HEADLINE := [0x1c8, 0x1ca]   # built, comes
const HELP_BOX := [0x1ce, 0x1d0]
const NEW := {built = 0x1be, comes = 0x1c0, active = 0x1c4, waits = 0x1c6, title = 3, names = 5, end = 0xa, under = 0xb, icons = 0x11, numbers = 0x16}
const OWN := {built = 0x1ae, comes = 0x1b0, active = 0x1ba, waits = 0x1bc, title = 0x31, names = 0xc, under = 0x15, icons = 3, numbers = 0x1e, marks = 0x27}
const OWN_ROLLS := [0x1b6, 0x1b8, 0x1b4]     # moves for the line below, above, stands again
const RED := 0x80050f69            # dark red, as the game writes it: a new thing that must be taken

var _new: Thing                    # the list at the left
var _mine: Thing                   # the list at the right
var _explains: Thing                   # words about the thing at the hand
var _active: Thing                 # the list that has the hand


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## Headline, explanation and both lists.
func _build() -> void:
	var p := page as PortSwapPage
	say(put(HEADLINE[0], HEADLINE[1]).part(3), p.word(p.TITLES.help), 0, 0, LINE)
	_explains = put(HELP_BOX[0], HELP_BOX[1])
	_mine = put(OWN.built, OWN.comes)
	_new = put(NEW.built, NEW.comes)
	say(_new.part(NEW.title), p.word(p.TITLES.won))
	say(_mine.part(OWN.title), p.word(p.TITLES.own))
	_active = _new                                       # without its movement: that comes only when the hand has changed lists (GotSwap_Step)


## The lines of both, the words about the thing, and which list has the hand.
func _paint() -> void:
	var p := page as PortSwapPage
	for i in p.things.shown:
		var there := i < p.won.size()
		var tone := RED if there and not p.may_go(p.won[i][0]) else 0
		say(_new.part(NEW.names + i), PortBag.thing(data, p.won[i][0]).name if there else "", tone)
		thing_icon(_new.part(NEW.icons + i), p.won[i][0] if there else 0)
		count(_new, NEW.numbers + i, p.won[i][1] if there else -1, 2, tone)
		if there and p.list == p.things:
			spots[i] = [_new, NEW.under + i]
	say(_new.part(NEW.end), p.word(p.TITLES.end), 0 if p.may_leave() else DARK)
	if p.list == p.things:
		spots[p.things.end()] = [_new, NEW.under + 5]
	var now := rolled(_mine, p.bag, OWN_ROLLS)
	for i in p.bag.shown + 1:
		var e: Array = p.own[now[i]] if now[i] >= 0 and now[i] < p.own.size() else []
		var tone := DARK if e and not p.bag.texts[now[i]][2] else 0
		say(_mine.part(OWN.names + i), PortBag.thing(data, e[0]).name if e else "", tone)
		thing_icon(_mine.part(OWN.icons + i), e[0] if e else 0)
		count(_mine, OWN.numbers + i, e[1] if e else -1, 2, tone)
		_mine.part(OWN.marks + i).show(not e.is_empty() and bool(e[2]))
		if i < p.bag.shown and p.bag.first + i < p.own.size() and p.list == p.bag:
			spots[p.bag.first + i] = [_mine, OWN.under + i]
	scroll(_mine, 2, OWN.names, OWN.names + 7, p.bag.at, p.own.size(), p.list == p.bag)
	say(_explains.part(3), PortPage.said(data, "things", p.at_hand()) if p.at_hand() else "", 0, 0, LINE)
	var at := _new if p.list == p.things else _mine
	if at != _active:
		play(_new, NEW.active if at == _new else NEW.waits)
		play(_mine, OWN.active if at == _mine else OWN.waits)
		_active = at
