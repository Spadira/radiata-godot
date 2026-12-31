class_name PortLookBox
extends PortLook
## The list of a shelf, of the library, of the phonograph, or of what can be handed over, and the box with the words below it (BoxList_Build, BoxList_Write, BoxList_WriteExtra, BoxHelp_Write).

const TAKES := [0xa, 0x0c, 0x0e, 0x10]         # taking and playing: built, comes, goes, lines stand again
const GIVES := [0x16, 0x0c, 0x0e, 0x18]        # putting back and handing over: another paper
const DOWN := 0x12                 # the lines move for one more below
const UP := 0x14                   # and above
const HELP_BOX := [0x1e, 0x20]     # words about the thing: comes, stands
const ICONS := 3                   # parts of the list: eight, and one more that is seen while the lines move
const NAMES := 0xc
const UNDER := 0x15                # what the hand points at
const NUMBERS := 0x1e
const HEAD := 0x28

var _list: Thing
var _words: Thing


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## Which paper: kinds 1, 3, 5 and 7 have the second (BoxPage_SetShapeShelf and its sisters).
func _papers() -> Array:
	return GIVES if (page as PortBoxPage).how in [1, 3, 5, 7] else TAKES


## List and words.
func _build() -> void:
	_list = put(_papers()[0], _papers()[1])
	_words = put(HELP_BOX[0], HELP_BOX[1])


## Headline, lines, words about the one at the hand.
func _paint() -> void:
	var p := page as PortBoxPage
	say(_list.part(HEAD), p.headline())
	var now := rolled(_list, p.list, [DOWN, UP, _papers()[3]])
	for i in p.list.shown + 1:
		var e: Array = p._shown[now[i]] if now[i] >= 0 else []
		var n: int = e[0] if e else 0
		var tone := BLACK if e and p.list.texts[now[i]][2] else DARK
		say(_list.part(NAMES + i), str(p.list.texts[now[i]][0]) if e else "", tone if n else 0)
		thing_icon(_list.part(ICONS + i), n)
		count(_list, NUMBERS + i, e[1] if n else -1, 2, tone)
		if i < p.list.shown and p.list.first + i < p._shown.size():
			spots[p.list.first + i] = [_list, UNDER + i]
	if not p._shown:                                     # an empty list still has a place for the hand
		spots[0] = [_list, UNDER]
	scroll(_list, 2, NAMES, NAMES + 7, p.list.at, p._shown.size())
	say(_words.part(3), p._about.text, 0, 0, LINE)
