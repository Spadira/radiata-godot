class_name PortLookExchange
extends PortLook
## Won things and the bag beside each other over the fight that is out of focus (WonDiscard_Draw, BagDiscard_Draw, DiscardNote_Build, DiscardList_SetActive).

## The two lists: built, comes, has the hand, waits, moves for the line below and above, stands again; the first parts of pictures, names, numbers and bright lines;
## places of the two arrows; part of the title.
const WON := {built = 0xaa, comes = 0xac, active = 0xb6, waits = 0xb8, below = 0xb2, over = 0xb4, stands = 0xb0, icons = 2, names = 8, numbers = 0xe, lines = 0x14, arrows = 0x1c, title = 0x1a}
const BAG := {built = 0x90, comes = 0x92, active = 0xba, waits = 0xbc, below = 0x98, over = 0x9a, stands = 0x96, icons = 2, names = 0xb, numbers = 0x14, lines = 0x1d, arrows = 0x28, title = 0x26}
const END := [0x1e, 0x1f]          # "End" below the won things: word, bright line
const NOTE := [0xbe, 0xc0]         # explanation: built, comes
const SAYS := [0xc4, 0xc6]         # line at the top
const ARROWS := [0x5a, 0x5c]       # up and down

var _won: Thing  # list at the left
var _bag: Thing  # list at the right
var _note: Thing  # explanation
var _mark: Thing                   # bright line of the won thing that was chosen, while the hand is in the bag; null = away
var _signs := {}                   # list -> its two arrows, null = nothing more that way
var _firsts := {}                  # list -> number of the first line that is drawn
var _shifts := {}                   # list -> its lines move, and then stand again
var _active: Thing                 # the list that has the hand


## Its pictures lie in the pack of the fight.
func _own() -> String:
	return "fight"


## The page it draws, with its own type.
func _p() -> PortExchangePage:
	return page as PortExchangePage


## Line at the top, explanation, both lists.
func _build() -> void:
	var p := _p()
	say(put(SAYS[0], SAYS[1]).part(2), p.word(p.TITLES.help))
	_note = put(NOTE[0], NOTE[1])
	_won = put(WON.built, WON.comes)
	_bag = put(BAG.built, BAG.comes)
	say(_won.part(WON.title), p.word(p.TITLES.won))
	say(_won.part(END[0]), p.word(p.TITLES.end))
	say(_bag.part(BAG.title), p.word(p.TITLES.own))
	then(_won, WON.active)                               # it has the hand from the start, and so comes further in (ResultPage_StepDiscard, DiscardList_SetActive)
	_active = _won
	for t: Thing in [_won, _bag]:
		_signs[t] = [null, null]


## Lines, explanation, arrows, and which list has the hand. The hand is the plain one: here nothing has a price.
func _paint() -> void:
	var p := _p()
	hand_without_price()
	_lines(_won, WON, p.things, p.won, p.things.end())
	_lines(_bag, BAG, p.bag, p.own, p.own.size())
	if p.list == p.things:
		spots[p.things.end()] = [_won, END[1]]
	say(_note.part(2), PortPage.said(data, "things", p.at_hand()) if p.at_hand() else "", 0, 0, LINE)
	var now := _won if p.list == p.things else _bag
	if now != _active:
		play(_won, WON.active if now == _won else WON.waits)
		play(_bag, BAG.active if now == _bag else BAG.waits)
		_active = now
		if _mark:
			leave(_mark)
			_mark = null
		if now == _bag:
			_mark = put(BAR, -1)
			_mark.begin(FLASH[_pack], 0, 0)


## The lines of one list. When it has scrolled by one line, the old ones move first and the new one comes in below or above them (WonDiscard_LineDown, _LineUp).
func _lines(t: Thing, how: Dictionary, rows: PortPage.Rows, of: Array, many: int) -> void:
	var by: int = rows.first - _firsts.get(t, rows.first)
	if absi(by) == 1 and not _shifts.has(t) and not still:
		_shifts[t] = true
		_line(t, how, rows.shown, rows, of, rows.first + rows.shown - 1 if by > 0 else rows.first)
		play(t, how.below if by > 0 else how.over)
	_firsts[t] = rows.first
	for i in rows.shown:
		if not _shifts.has(t):
			_line(t, how, i, rows, of, rows.first + i)
		if rows == page.list and rows.first + i < many:
			spots[rows.first + i] = [t, how.lines + i]
	for i in 2:
		var on: bool = rows == page.list and not _shifts.has(t) and (rows.first > 0 if i == 0 else rows.first + rows.shown < many)
		if on and not _signs[t][i]:
			_signs[t][i] = put(ARROWS[i], ARROWS[i])
			follow(_signs[t][i], t, how.arrows + i)
		elif not on and _signs[t][i] and (rows != page.list or not _shifts.has(t)):
			_along.erase(_signs[t][i])
			leave(_signs[t][i])
			_signs[t][i] = null


## Thing k of the list in line i of the paper; nothing behind the last.
func _line(t: Thing, how: Dictionary, i: int, rows: PortPage.Rows, of: Array, k: int) -> void:
	var there := k < of.size()
	var tone := 0 if there and rows.texts[k][2] else DARK
	say(t.part(how.names + i), PortBag.thing(data, of[k][0]).name if there else "", tone)
	thing_icon(t.part(how.icons + i), of[k][0] if there else 0)
	var p := t.part(how.numbers + i)
	p.number = PortFlat.digits(of[k][1], 2) if there else []
	p.tint = Thing.tone(tone) if tone else Color(0, 0, 0, 0)


## Do the lines of the list with the hand still move?
func rolling() -> bool:
	return _shifts.has(_active)


## The boxes of the result slide out below, and lines that have moved are written anew.
func step() -> void:
	super.step()
	if _p().under:
		_p().under.flat.step()
	for t: Thing in _shifts.keys():
		if not t.runs.has(0):
			_shifts.erase(t)
			play(t, (WON if t == _won else BAG).stands)
			touched = true
	if _mark:
		lay_bar(_mark, [_won, WON.lines + _p().things.at - _p().things.first])


## The list looks at no button while it moves (DiscardList_ReadPad).
func _waits_with(_what: String) -> bool:
	return true
