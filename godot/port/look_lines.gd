class_name PortLookLines
extends PortLookMenu
## A page of ours in the manner of the game: one sheet of paper, a caption, lines with what they are set to at the right. The settings, and what asks for it with `framed`.
## What is told about a line of the settings stands on the sheet itself, below the lines, as in the original (MenuSetting_Explain 00419ab0); other pages have a note beside them.
## The caption is what the page's property `title` says, else "Settings"; a list longer than eleven lines is scrolled.

const ROWS := 11  # most lines at once
const ROWS_OVER_TOLD := 7           # with the text of the settings below them; so many has the original's list too
const ROWS_BESIDE_NOTE := 9         # in a narrow picture: the note would lie over the values of the last two
const NARROW := 1.5                # broader than high by less than this
const WIDE := 1.95                 # of the paper
const LOWER := 26.0  # the note lies so much lower
const NOTE := 235.0                # columns for what is told about a line
const TOLD_BELOW := 227.0           # from the first line down to the text of the settings: the height it has there (animation 1b8, part 8)
const TOLD_SCALE := Vector2(0.7, 1.4)      # of its letters there
const TOLD_WIDE := 436.0            # columns the sheet has for it
const RIGHT := 128                 # where the words at the right end

var _rows: Thing  # the sheet
var _most := ROWS                  # lines the page itself wants at once
var _note: Thing                   # what the line with the cursor is about

var _told: Piece                   # the text of the settings on the sheet


## Takes the sheet of the combo page, broader, and adds a word at the right to each line.
func _build() -> void:
	no_streak = true                                     # SettingsMenu_Build makes none
	if _field():
		ground("Settings")
	else:
		var tint := put(0x12, 0x12)
		for i in 2:
			tint.part(3 + i).show(false)
		broad(tint)
	_most = mini(ROWS, page.list.shown)
	_rows = put(0xb4)
	for i: int in [1, 2, 4]:
		_rows.part(i).scale.x = WIDE - 0.15 * int(i == 4)
	while _rows.pieces.size() < 0x1b + ROWS - 1 + int(page is PortSettings):      # the picture has room for one word less at the right
		var last := _rows.part(_rows.pieces.size())
		var p := Piece.new()
		p.order = last.order
		p.bits = last.bits
		p.size = last.size
		p.tint = last.tint
		p.shadow = last.shadow
		_rows.pieces.append(p)
	_rows.part(0x1a).scale = _rows.part(0x10).scale
	if page is PortSettings:
		_told = _rows.pieces[-1]
		_told.scale = TOLD_SCALE
		_told.show(false)
	_fit()


## As many lines as have room above the text or beside the note.
func _fit() -> void:
	var many := mini(_most, ROWS_OVER_TOLD) if _told else mini(_most, ROWS_BESIDE_NOTE) if page.get("_about") is Label and size.x < size.y * NARROW else _most
	if page.list.shown != many:
		page.list.shown = many
		page.list.draw_up()


## The added word goes along with the two above it, the text with the first line.
func step() -> void:
	super.step()
	if _rows:
		_rows.part(0x1a + ROWS).at.y = 2 * _rows.part(0x19 + ROWS).at.y - _rows.part(0x18 + ROWS).at.y
	if _told:
		_told.at = _rows.part(5).at + Vector2(0, TOLD_BELOW)


## Caption, lines, what is told about the line, and the knob for long lists.
func _paint() -> void:
	_fit()
	var title: Variant = page.get("title")
	say(_rows.part(3), title if title is String else "Settings")
	lines(_rows, 5, 0x10, page.list)
	for i in range(page.list.shown, ROWS):
		say(_rows.part(5 + i), "")
	for i in ROWS:
		var k := page.list.first + i
		var p := _rows.part(0x1b + i)
		p.show(false)
		p.scale = Vector2(0.6, 1.2)
		p.colour(_rows.part(5).colours[0])
		var text: Array = page.list.texts[k] if i < page.list.shown and k < page.list.texts.size() else ["", "", true]
		say(p, str(text[1]), 0 if text[2] else DARK, 2)
		p.at.x = RIGHT - p.size.x * p.scale.x - _rows.at.x
	var about: Variant = page.get("_about")
	var told: String = (about as Label).text.strip_edges() if about is Label else ""
	if _told:
		_told.colour(_rows.part(5).colours[0])
		say(_told, fitting(_told, told, TOLD_WIDE), 0, 0, LINE)
	elif told and not _note:
		_note = put(0x84, 0x64)
		_note.at.y += LOWER                              # beside the last lines; in a narrow picture it lies on the paper, and those lines stay empty
		var front: int = _rows.pieces.map(func(p: Piece) -> int: return p.order).min() - _note.pieces.map(func(p: Piece) -> int: return p.order).max()      # smaller = nearer
		for p in _note.pieces:
			p.order += front - 1
	if _note:
		_note.pieces_shown = told != ""
		var words := _note.part(3)
		say(words, broken(words, told.replace("\n", " "), NOTE), 0, 0, LINE)
	no_knob = page.list.texts.size() <= page.list.shown
	scroll(_rows, 2, 5, 3 + page.list.shown, page.list.at, page.list.texts.size())
