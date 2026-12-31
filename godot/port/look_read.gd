class_name PortLookRead
extends PortLookFriendsPicture
## The page of a book or a letter, with an arrow where there is a page before or after (MenuReader_Write).

const PAPER := 0x1d6               # three sheets beside one another and the place of the text
const ARROWS := [0x1da, 0x1d8]     # to the page before, to the next
const LINES_APART := 0x20          # from line to line

var _paper: Thing
var _arrows: Array = [null, null]  # null = no page that way


## Were its sheets exported? Older data lacks them.
static func have() -> bool:
	return PortLook.have() and FileAccess.file_exists(data.path_join("flat/paper_2b_1b_0.png"))


## The paper, and the dark sheets below and above it.
func _build() -> void:
	_paper = put(PAPER, -1)
	_curtains()


## The text of the open page and the arrows.
func _paint() -> void:
	var p := page as PortReadPage
	say(_paper.part(4), p.pages[p.at], 0, 0, LINES_APART)
	for i in 2:
		var on := p.at > 0 if i == 0 else p.at + 1 < p.pages.size()
		if on and not _arrows[i]:
			_arrows[i] = put(ARROWS[i], ARROWS[i])
		elif not on and _arrows[i]:
			leave(_arrows[i])
			_arrows[i] = null
	_shade()
