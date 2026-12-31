class_name PortReadPage
extends PortFriendsPicture
## A book or a letter is read: its pages in turn (MenuReader_Read, MenuReader_WaitFiles).
## The page below gets dark in 15 rounds, this one comes out of the dark in 15, and the same back; no button counts meanwhile.

const TURNS := 1                   # noise of a page (MenuSound_OpenReader)

var pages: Array = []  # texts
var at := 0  # page that is open
var _text: Label  # shows it
var _where: Label  # page of how many


## name: title of the book.
static func open(name: String, texts: Array) -> PortReadPage:
	var p := PortReadPage.new()
	p.small = PortLookRead.have()                        # the page below stays as it is
	p.stage = 0 if p.small else 2                        # without the sheets it simply stands there
	p.darkens = 15.0
	p.pages = texts if texts else ["The pages of this book are missing in the data."]
	p._text = words("", 22)
	p._text.custom_minimum_size = Vector2(640, 380)
	p._where = words("", 16, GREY)
	p.ground(box(column([words(name, 26, GOLD), p._text, p._where]), 1.0), 0.9)
	p._write()
	return p


## Shows the page.
func _write() -> void:
	_text.text = pages[at]
	_where.text = "%d / %d" % [at + 1, pages.size()]
	if picture:
		picture.touched = true


## L1 a page back, R1 one on, circle closes without a noise. The arrows and yes, which closes at the last page, are ours.
func act(what: String) -> void:
	if stage != 2 or again:                              # only a new press counts (MenuReader_Read)
		return
	var by := 1 if what in ["R1", "yes", "right", "down", "page down"] else -1 if what in ["L1", "left", "up", "page up"] else 0
	if by and at + by >= 0 and at + by < pages.size():
		at += by
		noise(TURNS)
		_write()
	elif what in ["yes", "no"]:
		if picture:
			stage = 3
		else:
			close(null)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookRead.new() if PortLookRead.have() else null
