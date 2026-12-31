class_name PortLookLessons
extends PortLook
## The sheet with the lessons (WeaponBook_Build, WeaponBook_Write, WeaponBook_WriteLine).

const SHEET := [0x140, 0x142]
const NUMBERS := 8                 # parts of the ten lines: number, mark, words, line below
const MARKS := 0x13
const WORDS := 0x1e
const UNDER := 0x29
const HEAD := 0x34
const TIME := 0x35
const QUESTION := "?"
const ROLLS := [0x148, 0x14a, 0x146]  # lines move for one more below, above; stand again (WeaponBook_Build)

var _book: Thing
var _times: Array[Piece] = []


## Its pictures lie in this pack.
func _own() -> String:
	return "screens"


## Lays out the sheet and what never changes: the head and the word over the times.
func _build() -> void:
	var p := page as PortLessonsPage
	_book = put(SHEET[0], SHEET[1])
	say(_book.part(HEAD), p.caption(p.kind))
	say(_book.part(TIME), p.caption(0))
	for i in 11:                                         # the time stands in the same line, but at a column of its own
		var of := _book.part(WORDS + i)
		var t := Piece.new()
		t.order = of.order
		t.scale = of.scale
		t.size = of.size
		t.colours = of.colours.duplicate()
		_book.pieces.append(t)
		_times.append(t)


## The ten lines that are in view, and the one that comes in: number, words or question marks (as many as the text has letters without spaces, at most 20), tick, time; and where the hand points.
func _paint() -> void:
	var p := page as PortLessonsPage
	var now := rolled(_book, p.list, ROLLS)
	for i in 11:
		var n := now[i]
		if i < 10:
			spots[p.list.first + i] = [_book, UNDER + i]
		if n < 0:                                        # the eleventh is seen only while the list moves
			for t: Piece in [_book.part(NUMBERS + i), _book.part(WORDS + i), _times[i]]:
				say(t, "")
			_book.part(MARKS + i).show(false)
			continue
		var how := p.reached(n)
		var l := p.lesson(n)
		var many := mini((l[0] + l[2]).replace(" ", "").length(), 20)
		say(_book.part(NUMBERS + i), "%02d" % (n + 1))
		say(_book.part(WORDS + i), l[0] if how >= PortLessonsPage.OPEN else QUESTION.repeat(many))
		say(_times[i], l[2] if how >= PortLessonsPage.OPEN else "")
		_times[i].set_meta("x", float(l[1]))
		_book.part(MARKS + i).show(how == PortLessonsPage.DONE)
	scroll(_book, 1, WORDS, WORDS + 9, p.list.at, PortLessonsPage.MANY)
	_place_times()


## The times go along when the sheet slides in.
func step() -> void:
	super.step()
	_place_times()


## Each time stands in its line, at the column the texts give.
func _place_times() -> void:
	for i in _times.size():
		var of := _book.part(WORDS + i)
		_times[i].at = of.at + Vector2(_times[i].get_meta("x", 0.0), 0)
