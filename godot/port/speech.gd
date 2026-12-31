class_name PortSpeech
extends Control
## How speech and questions look (Text_*, TextWindow_*, MessageMarks_*, Question_Update of the game): letters in the middle over the scene without a box, the name on a strip at the left, or opposite a portrait,
## a white corner when a button is waited for; a question lies on a sheet of paper with a sign beside it and a pen before the answer, in a talk each answer stands in a cloud (clouds.gd).
## The rules, what is said and when, are in message.gd. Not here without the pictures of tools/export_screens.py.

const LETTERS := Vector2(0.7, 1.4)  # their scale
const HIGH := 32 * 1.4  # height of a line
const LOW := [190.0, 208.0, 216.0]  # lower edge of the last line below the middle of the picture, with one, two, and three or more lines (command 4.0 of every page of speech on the disc)
const LINE := 40.0  # from line to line
const SHADOW := Vector2(3, 3)  # how far it lies off
const SAYS := 0x805f696a  # colour of what is said
const NAME := 0x80215a80  # colour of the name
const NAME_AT := 300.0  # outer edge of the name's strip, from the middle of the picture
const NAME_UP := 72.0  # top of the strip above the lower edge of the first line: 118, 96, 64 with one, two, three lines (third word of command 14.e, MessageCmd_Plate)
const EDGE := 0x14  # from the name to the end of its strip
const LATER := 8.0  # the letters of the name come so many rounds after it
const CLEARS := 24.0  # and take so many
const STANDS := 4.0  # rounds a name that is sent away still stands
const FADES := 3.0  # then it fades in so many

## The name of who speaks on its strip. It stays from page to page while it is the same one at the same place (NamePlate_ComeIn 002f44a0).
class Plate:
	var of: Array = []             # person, name, side and height
	var name: PortFlat.Piece
	var strip: PortFlat.Piece
	var left := true               # it stands at the left
	var age := 0.0                 # rounds since it came
	var gone := -1.0               # rounds since it was sent away, below 0 = it stays

const MARK := Vector2(300, 220)  # where the corner lies that waits for a button, from the middle (MessageMarks_ShowHand)
const CORNER := 2                  # its moving picture: it rises and falls
const ANSWER := 28.0               # Question_Update: lines are so far apart, whatever the text says
const GAP := 12.0  # between question and answers
const ROOM := 32.0  # round the words on the paper
const BOX := 1                     # moving pictures: the paper and the sign, the pen and the line under the answer, that it blinks
const PEN := 2  # pen with its line
const BLINK := 3  # its movement
const MOVES := 6.0  # rounds the pen needs to another answer
const TRAIL := Vector2(19, 19)  # from the pen's own place to where its dark streak runs
const COMES := 20.0  # rounds the paper needs to slide in
const BEYOND := 320.0  # lines from the middle to where a paper from above begins, without half its height
const NOTE := [0]  # as answers: only a text on the paper, one answer without a line
const INK := 0x80070c14  # colour of the letters on paper
const INK_9 := 0x80000000  # of window 9 (Question_Update)

var flat: PortFlat  # sheets and pieces
var name_left := true              # where the name stands: left, but opposite a portrait that is there (MessageCmd_Plate)
var sign_of := 0                   # of the next question: faces, flag; 0 = none
var ways := [Vector2.LEFT, Vector2.RIGHT]      # the side its paper comes from and the one it leaves to
var ink := INK                     # of the next paper
var speaks := 0                    # the person who has the next page, without a copy: two with the same name have a plate each
var _plate: Plate                  # null = nobody
var _going: Array[Plate] = []      # sent away, but still to be seen
var _names: PortFlat.Thing         # holds them all
var _lines: Array[PortFlat.Piece] = []  # of what is said: a line, or a part of one where the letters change
var _before: Array[int] = []            # letters of the page before each of them
var _looks: Array = []                  # [letters before it, width, height, colour] where they change, 0 = as usual
var _text: PortFlat.Thing  # holds the lines
var _paper: PortFlat.Thing  # of a question, null = none
var _pen: PortFlat.Thing  # null = no question
var _rows: Array = []              # lines of each answer, [] = no question
var _first := 0.0                  # height of the pen at the first answer
var _pen_at := 0.0  # height it moves to
var _age := 0.0  # rounds since it came
var _out := -1.0                   # rounds since the paper began to leave, -1 = it stays
var _waits := false  # a button goes on
var _open := false                 # something is said; else only a name may still be going
var _marks: PortFlat               # the sheet of that corner (tools/export_speech_mark.py)
var _corner: PortFlat.Thing        # null while no button is waited for
var _clouds: PortClouds            # the answers of a talk


## null without the pictures or letters.
static func open(data: String, mods: Mods) -> PortSpeech:
	var f := PortFlat.open(data, "common", mods)
	if not f.there() or not PortLetters.of(data, mods):
		f.free()
		return null
	var s := PortSpeech.new()
	s.set_anchors_preset(PRESET_FULL_RECT)
	s.mouse_filter = MOUSE_FILTER_IGNORE
	s.flat = f
	s.add_child(f)
	s._marks = PortFlat.open(data, "speech", mods)
	s.add_child(s._marks)
	s._clouds = PortClouds.new(s._marks)
	s._text = s._blank()
	s._names = s._blank()
	s.visible = false
	return s


## A thing without pieces of its own.
func _blank() -> PortFlat.Thing:
	var t := flat.make(-1)
	return t


## Adds a line of letters to a thing.
func _write(t: PortFlat.Thing, text: String, tone: int, order := 0) -> PortFlat.Piece:
	var p := PortFlat.Piece.new()
	p.text = text
	p.size = Vector2(32, 32)
	p.scale = LETTERS
	p.shadow = SHADOW
	p.order = order
	p.colour(PortFlat.Thing.tone(tone))
	t.pieces.append(p)
	return p


## Shows a page: who: name or "", text: lines, answers: how many lines each answer has; they are the last ones of the text, and then it is a question on paper; NOTE = a paper with nothing to choose.
## looks: where letters are larger, smaller or coloured (commands 3.0 and 2.0 of the texts); low: lower edge of each line, where it is not the usual one (4.0), and high: upper edge of the name's strip then.
func say(who: String, text: String, answers := [], looks := [], low := [], high := NAN) -> void:
	_clear()
	visible = true
	_age = 0
	_out = -1
	_open = true
	_rows = answers
	_looks = looks
	var rows := text.split("\n")
	if answers:
		_plate_goes()
		_ask(rows)
		return
	var first: float = LOW[mini(rows.size(), LOW.size()) - 1] - LINE * (rows.size() - 1)  # lower edge of the first line
	var before := 0
	for i in rows.size():
		_row(_text, rows[i], before, NAN, low[i] if i < low.size() else first + LINE * i, SAYS)
		before += rows[i].length() + 1
	if who:
		_plate_comes(who, first - NAME_UP if is_nan(high) else high)
	else:
		_plate_goes()
	flat.queue_redraw()


## The name of who has the page. The same one stays as it is, also if it was just going; another one opens while the old one goes (NamePlate_ComeIn, TextWindow_BeginIn 002f54d0).
func _plate_comes(who: String, y: float) -> void:
	var of := [speaks, who, name_left, y]
	if _plate and _plate.of == of:
		if _plate.gone >= STANDS:
			_plate.age = LATER + CLEARS
		_plate.gone = -1
		_look_of(_plate)
		return
	_plate_goes()
	var p := Plate.new()
	p.of = of
	p.left = name_left
	p.name = _write(_names, who, NAME)
	var long := flat.wide(who, LETTERS.x)
	p.name.at = Vector2(EDGE - NAME_AT if name_left else NAME_AT - EDGE - long, y - 6)
	p.name.shadow = Vector2(2, 2)
	p.strip = PortPlaceSign.stroke(Vector2(-NAME_AT if name_left else NAME_AT, y), long, not name_left)
	p.strip.order = 2
	_names.pieces.append(p.strip)
	_plate = p
	_look_of(p)


## The name goes: it stands for a moment and fades (NamePlate_GoOut 002f4470).
func _plate_goes() -> void:
	if _plate and _plate.gone < 0:
		_plate.gone = 0
		_going.append(_plate)


## One round of the names.
func _plates_step() -> void:
	if _plate and _plate.gone < 0:
		_plate.age += 1
		_look_of(_plate)
	for p: Plate in _going.duplicate():
		if p.gone < 0:                                   # it is wanted again
			_going.erase(p)
			continue
		p.gone += 1
		_look_of(p)
		if p.gone >= STANDS + FADES:
			_going.erase(p)
			_names.pieces.erase(p.name)
			_names.pieces.erase(p.strip)
			if _plate == p:
				_plate = null


## How far the strip is open, and how solid it and the letters are; they come later (TextWindow_Update 002f4a70).
func _look_of(p: Plate) -> void:
	var goes := 1 - clampf((p.gone - STANDS) / FADES, 0, 1)
	PortPlaceSign.open_stroke(p.strip, p.age, goes, not p.left)
	p.name.colour(Color(PortFlat.Thing.tone(NAME), clampf((p.age - LATER) / CLEARS, 0, 1) * goes))


## One line in as many pieces as it has kinds of letters, all standing on its lower edge. before: letters of the page before it; x: left edge, NAN = its middle is that of the picture.
func _row(t: PortFlat.Thing, text: String, before: int, x: float, low: float, tone: int, order := 0) -> void:
	var parts := [[0, 0.0, 0.0, 0]]
	for l: Array in _looks:
		var at := int(l[0]) - before
		if at <= 0:
			parts = [[0] + l.slice(1)]
		elif at < text.length():
			parts.append([at] + l.slice(1))
	var row: Array[PortFlat.Piece] = []
	var wide := 0.0
	for i in parts.size():
		var from: int = parts[i][0]
		var p := _write(t, text.substr(from, parts[i + 1][0] - from if i + 1 < parts.size() else -1), int(parts[i][3]) if parts[i][3] else tone, order)
		if parts[i][1]:
			p.scale = Vector2(parts[i][1], parts[i][2])
		p.at = Vector2(wide, low - 32 * p.scale.y)
		wide += flat.wide(p.text, p.scale.x)
		row.append(p)
		_lines.append(p)
		_before.append(before + from)
	for p in row:
		p.at.x += -wide / 2 if is_nan(x) else x


## The same page in other words; its strip stays open.
func say_again(who: String, text: String, looks := [], low := [], high := NAN) -> void:
	var age := _age
	say(who, text, _rows, looks, low, high)
	_age = age
	if _pen and _age >= COMES:
		_pen_comes()


## The answers of a talk (text command 15.4) as clouds, what is asked on the same page below them; on most pages nothing is. who, text: name and what is asked; right: the leader's portrait stands at the right.
## false = these answers cannot stand in clouds, or their pictures were not exported.
func think(who: String, text: String, answers: PackedStringArray, right: bool) -> bool:
	if not _clouds.can(answers):
		return false
	say(who if text else "", text)
	letters(text.length())
	_clouds.show(answers, right)
	return true


## Which answer lies under this point of the picture, 1 the first, 0 = none. Only clouds hear the mouse.
func under(point: Vector2) -> int:
	return _clouds.under(point)


## Takes everything away.
func _clear() -> void:
	_text.pieces.clear()
	_lines.clear()
	_before.clear()
	_waits = false
	_show_corner()
	_clouds.close()
	for t: PortFlat.Thing in [_paper, _pen]:
		if t:
			flat.leave(t)
	_paper = null
	_pen = null
	flat.streak = null


## Letters that are seen of the text; waits: all is said and a button goes on.
func letters(n: int, waits := false) -> void:
	for i in _lines.size():
		_lines[i].seen = maxi(n - _before[i], 0)
	if waits != _waits:
		_waits = waits
		_show_corner()
	flat.queue_redraw()


## The pen or the bubbles go to the first line of answer n, 1 the first.
func choose(n: int) -> void:
	if _clouds.up():
		_clouds.choose(n)
		return
	_pen_at = _first + _lines_of(_rows.slice(0, n - 1)) * ANSWER


## So many lines have these answers together.
func _lines_of(rows: Array) -> int:
	return rows.reduce(func(all: int, n: int) -> int: return all + n, 0)


## The paper is as large as question and answers together, and all lies round the middle of the picture.
func _ask(rows: PackedStringArray) -> void:
	var asked := rows.slice(0, maxi(rows.size() - _lines_of(_rows), 0))
	var choices := rows.slice(asked.size())
	var wide_of := func(all: PackedStringArray) -> float:
		var w := 0.0
		for r in all:
			w = maxf(w, flat.wide(r, LETTERS.x))
		return w
	_paper = flat.make(BOX)
	_pen = flat.make(PEN) if choices else null
	var pen := _pen.part(1).size.x if _pen else 0.0
	var asks: float = wide_of.call(asked)
	var says: float = wide_of.call(choices)
	var high_1 := asked.size() * ANSWER + 4 if asked else 0.0
	var high_2 := choices.size() * ANSWER + 4 + (GAP if asked else 0.0) if choices else 0.0
	var wide := maxf(asks, says + pen)
	var high := high_1 + high_2
	var paper := _paper.part(1)
	var beside := _paper.part(2)
	var room := beside.size.x + 32 if sign_of else 0.0
	var whole := Vector2(wide + ROOM + room, maxf(high, beside.size.y if sign_of else 0.0) + ROOM)
	paper.scale = whole / paper.size
	beside.at = Vector2(beside.size.x / 2 + 24 - whole.x / 2, 0)
	beside.cut.x += (sign_of - 1) * beside.size.x
	beside.show(sign_of > 0)
	var left := 16 - whole.x / 2 + (beside.size.x + 16 if sign_of else 0.0)
	var top := -high / 2 + ANSWER / 2 + 5
	var before := 0
	for i in asked.size():
		_line(asked[i], left + (wide - asks) / 2, top + ANSWER * i, before)
		before += asked[i].length() + 1
	left += (wide - says - pen) / 2
	top += high_1 + (GAP if asked else 0.0)
	for i in choices.size():
		_line(choices[i], left + pen, top + ANSWER * i, before)
		before += choices[i].length() + 1
	if not _pen:
		return
	_first = top - 8
	_pen_at = _first
	_pen.place = Vector2(left + pen / 2, _first)
	_pen.part(2).scale.x = says / 256
	flat.streak = PortHandTrail.new()
	flat.streak_order = _pen.part(1).order + 1


## The pen is there once the paper stands; until then both its parts are hidden (Question_Update). Only a look: when the question listens is up to message.gd.
func _pen_comes() -> void:
	_pen.part(1).show()
	_pen.part(2).show()
	_pen.begin(BLINK)


## Answered: the line under the answer goes at once, the paper slides out within 20 rounds (Question_Update, states 3 and 4).
func slide_out() -> void:
	_out = 0
	if _pen:
		_pen.runs.clear()
		_pen.part(2).show(false)


## One round of that.
func _slide() -> void:
	_lay(ways[1], minf(_out / COMES, 1))
	_out += 1


## The paper so far on its way out of the picture on this side, 0 = in its middle; above and below begin BEYOND lines and half the paper from there (Question_Update).
func _lay(side: Vector2, share: float) -> void:
	var p := _paper.part(1)
	_paper.at = side * share * Vector2((flat.COLUMNS + p.size.x * p.scale.x) / 2 * flat.size.x / flat.unit().x / flat.COLUMNS, BEYOND + p.size.y * p.scale.y / 2)
	if _pen:
		_pen.at = _paper.at


## Another paper for a question with a colour; 0 = the usual one.
func dress(colour: int) -> void:
	if colour:
		_paper.part(1).palette = 2


## A line in ink on the paper, its middle at this height.
func _line(text: String, x: float, middle: float, before: int) -> void:
	_row(_paper, text, before, x, middle + HIGH / 2, ink, -1)
	for p in _lines:
		p.shadow = Vector2.ZERO


## One round.
func step() -> void:
	if not visible:
		return
	_age += 1
	_plates_step()
	if _paper:
		_lay(ways[0], 1 - minf(_age / COMES, 1))
		if _pen:
			if _age == COMES:
				_pen_comes()
			_pen.place.y = move_toward(_pen.place.y, _pen_at, ANSWER / MOVES)
			flat.streak.follow(_pen.at + _pen.place + _pen.part(1).at + TRAIL)
		if _out >= 0:
			_slide()
	flat.step()
	_marks.step()
	_clouds.step()


## Nothing is said any more.
func close() -> void:
	if _open:
		_open = false
		_clear()
		_plate_goes()
		flat.queue_redraw()


var _since := 0.0                  # sixtieths after the end that have not been a round yet


## After the end of what is said the name still goes. That runs by itself: nobody counts rounds for a message that is over.
func _process(delta: float) -> void:
	if _open or not visible:
		_since = 0
		return
	_since = minf(_since + delta * 60, 60)               # not all the hours that the computer has slept
	while _since >= 1:
		_since -= 1
		_plates_step()
	flat.queue_redraw()
	if _going.is_empty():
		visible = false


## The corner that says: a button goes on. It is not smoothed, and goes at once.
func _show_corner() -> void:
	if _corner:
		_marks.things.erase(_corner)
		_corner = null
	if _waits and _marks.there():
		_corner = _marks.make(CORNER)
		_corner.place = MARK
		_corner.part(1).show()                           # its movement leaves that to the game
		_corner.begin(CORNER)
	_marks.queue_redraw()
